import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../services/media_cache_service.dart';
import '../../services/photo_upload_tracker.dart';

class PhotoUploadCell extends StatefulWidget {
  final String url;
  final int index;
  final double height;
  final bool isPending;
  final VoidCallback onTap;
  final VoidCallback? onCancel;

  const PhotoUploadCell({
    super.key,
    required this.url,
    required this.index,
    required this.height,
    required this.isPending,
    required this.onTap,
    this.onCancel,
  });

  @override
  State<PhotoUploadCell> createState() => _PhotoUploadCellState();
}

class _PhotoUploadCellState extends State<PhotoUploadCell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;
  bool _isPreparingBlur = false;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    final trackerState = PhotoUploadTracker.instance.getState(widget.url);
    if (widget.isPending || (trackerState != null && !trackerState.isDone)) {
      _spinController.repeat();
    }

    // Brief blur-preparing reveal on first photo (matches HTML 420ms sharpen)
    if (widget.isPending && widget.index == 0) {
      final elapsed = trackerState != null
          ? DateTime.now().difference(trackerState.startedAt).inMilliseconds
          : 0;
      if (elapsed < 420) {
        _isPreparingBlur = true;
        Future.delayed(Duration(milliseconds: 420 - elapsed), () {
          if (mounted) {
            setState(() => _isPreparingBlur = false);
          }
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant PhotoUploadCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final trackerState = PhotoUploadTracker.instance.getState(widget.url);
    final shouldSpin =
        widget.isPending || (trackerState != null && !trackerState.isDone);
    if (shouldSpin && !_spinController.isAnimating) {
      _spinController.repeat();
    } else if (!shouldSpin && _spinController.isAnimating) {
      _spinController.stop();
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  Widget _buildImage() {
    final localPath = PhotoUploadTracker.instance.getLocalPath(widget.url);
    if (localPath != null) {
      return Image.file(
        File(localPath),
        fit: BoxFit.cover,
        height: widget.height,
        width: double.infinity,
        gaplessPlayback: true,
      );
    }

    return CachedNetworkImage(
      imageUrl: widget.url,
      cacheManager: MediaCacheService.instance.cacheManager,
      fit: BoxFit.cover,
      height: widget.height,
      width: double.infinity,
      memCacheWidth: 800,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (context, u) => Container(
        color: const Color(0xFF1F2024),
      ),
      errorWidget: (context, u, error) => Container(
        color: const Color(0xFF222222),
        child: const Center(
          child: Icon(
            Icons.broken_image_rounded,
            color: Color(0xFF929292),
            size: 24,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PhotoUploadTracker.instance,
      builder: (context, _) {
        final uploadState = PhotoUploadTracker.instance.getState(widget.url);
        final showBadge = widget.isPending || uploadState != null;
        final progress = uploadState?.progress ?? 0.08;
        final isDone = uploadState?.isDone ?? false;
        final isHidden = uploadState?.isHidden ?? false;

        if (isDone && _spinController.isAnimating) {
          _spinController.stop();
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: () {
                if (!widget.isPending) {
                  widget.onTap();
                }
              },
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(
                  begin: _isPreparingBlur ? 1.0 : 0.0,
                  end: _isPreparingBlur ? 1.0 : 0.0,
                ),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                builder: (context, blurT, child) {
                  final scale = 1.0 + (0.08 * blurT);
                  final sigma = 18.0 * blurT;
                  Widget img = Transform.scale(
                    scale: scale,
                    child: child,
                  );
                  if (sigma > 0.2) {
                    img = ImageFiltered(
                      imageFilter: ImageFilter.blur(
                        sigmaX: sigma,
                        sigmaY: sigma,
                      ),
                      child: img,
                    );
                  }
                  return img;
                },
                child: _buildImage(),
              ),
            ),

            // Centered 44x44 frosted upload progress badge
            if (showBadge)
              Positioned.fill(
                child: Center(
                  child: AnimatedOpacity(
                    opacity: isHidden ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 260),
                    child: AnimatedScale(
                      scale: isHidden ? 0.58 : 1.0,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      child: GestureDetector(
                        onTap: isDone ? null : widget.onCancel,
                        child: ClipOval(
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.46),
                                shape: BoxShape.circle,
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  AnimatedBuilder(
                                    animation: _spinController,
                                    builder: (context, _) {
                                      return Transform.rotate(
                                        angle: isDone
                                            ? 0.0
                                            : _spinController.value *
                                                2 *
                                                math.pi,
                                        child: TweenAnimationBuilder<double>(
                                          tween: Tween<double>(
                                            begin: progress,
                                            end: progress,
                                          ),
                                          duration:
                                              const Duration(milliseconds: 140),
                                          builder: (context, p, _) {
                                            return CustomPaint(
                                              size: const Size(44, 44),
                                              painter: _UploadRingPainter(
                                                progress: p,
                                              ),
                                            );
                                          },
                                        ),
                                      );
                                    },
                                  ),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 200),
                                    transitionBuilder: (child, anim) =>
                                        FadeTransition(
                                      opacity: anim,
                                      child: ScaleTransition(
                                        scale: anim,
                                        child: child,
                                      ),
                                    ),
                                    child: isDone
                                        ? const Icon(
                                            Icons.check_rounded,
                                            key: ValueKey('done'),
                                            color: Colors.white,
                                            size: 18,
                                          )
                                        : const Icon(
                                            Icons.close_rounded,
                                            key: ValueKey('cancel'),
                                            color: Colors.white,
                                            size: 17,
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _UploadRingPainter extends CustomPainter {
  final double progress;
  _UploadRingPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 19.5;

    final trackPaint = Paint()
      ..color = Colors.white.withOpacity(0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawCircle(center, radius, trackPaint);

    final progressPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round;

    final sweepAngle = (progress.clamp(0.05, 1.0)) * 2 * math.pi;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweepAngle,
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _UploadRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

