import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme.dart';

/// 1:1 Telegram iOS swipe-to-archive / mute / delete chat row wrapper.
class SwipeableChatTile extends StatefulWidget {
  final int chatId;
  final bool isOpen;
  final bool isMuted;
  final bool isArchived;
  final bool canDelete;
  final Widget child;
  final ValueChanged<bool> onOpenChanged;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onToggleMute;
  final VoidCallback onArchive;
  final VoidCallback? onDelete;

  const SwipeableChatTile({
    super.key,
    required this.chatId,
    required this.isOpen,
    required this.isMuted,
    required this.isArchived,
    this.canDelete = true,
    required this.child,
    required this.onOpenChanged,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleMute,
    required this.onArchive,
    this.onDelete,
  });

  @override
  State<SwipeableChatTile> createState() => _SwipeableChatTileState();
}

class _SwipeableChatTileState extends State<SwipeableChatTile>
    with TickerProviderStateMixin {
  static const double _openOffset = 208.0;
  static const double _archiveThreshold = 232.0;
  static const double _maxDrag = 355.0;

  late final AnimationController _slideController;
  late Animation<double> _slideAnim;

  late final AnimationController _flyController;
  late Animation<double> _flyXAnim;
  late Animation<double> _flyOpacityAnim;

  double _offset = 0.0; // positive px shifted to the left
  bool _archiveArmed = false;
  bool _isDragging = false;
  bool _isCollapsing = false;
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    )..addListener(() {
        if (!_isDragging && mounted) {
          _applyOffset(_slideAnim.value);
        }
      });
    _slideAnim = AlwaysStoppedAnimation<double>(widget.isOpen ? _openOffset : 0.0);

    _flyController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _flyXAnim = const AlwaysStoppedAnimation<double>(0.0);
    _flyOpacityAnim = const AlwaysStoppedAnimation<double>(1.0);

    if (widget.isOpen) {
      _offset = _openOffset;
    }
  }

  @override
  void didUpdateWidget(covariant SwipeableChatTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatId != widget.chatId) {
      _slideController.stop();
      _flyController.stop();
      _isCollapsing = false;
      _archiveArmed = false;
      _offset = widget.isOpen ? _openOffset : 0.0;
      return;
    }
    if (oldWidget.isOpen && !widget.isOpen && !_isDragging && _offset > 0) {
      _animateTo(0.0);
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _slideController.dispose();
    _flyController.dispose();
    super.dispose();
  }

  static double _smoothstep(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  void _applyOffset(double dx) {
    final next = dx < 0 ? 0.0 : dx;
    bool armed = _archiveArmed;
    if (!armed && next >= _archiveThreshold) {
      armed = true;
      HapticFeedback.mediumImpact();
    } else if (armed && next < _archiveThreshold - 18.0) {
      armed = false;
      HapticFeedback.selectionClick();
    }
    setState(() {
      _offset = next;
      _archiveArmed = armed;
    });
  }

  void _animateTo(double target) {
    _slideController.stop();
    final start = _offset;
    _slideAnim = Tween<double>(begin: start, end: target).animate(
      CurvedAnimation(
        parent: _slideController,
        curve: const Cubic(0.22, 1.06, 0.36, 1.0),
      ),
    );
    _slideController.forward(from: 0.0);
  }

  void _open() {
    _archiveArmed = false;
    widget.onOpenChanged(true);
    _animateTo(widget.canDelete ? _openOffset : 142.0);
  }

  void _close() {
    _archiveArmed = false;
    if (widget.isOpen) {
      widget.onOpenChanged(false);
    }
    _animateTo(0.0);
  }

  Future<void> _runArchiveOut() async {
    if (_isCollapsing) return;
    HapticFeedback.lightImpact();
    if (widget.isOpen) {
      widget.onOpenChanged(false);
    }
    final screenW = MediaQuery.of(context).size.width;
    setState(() {
      _archiveArmed = true;
      _isCollapsing = true;
    });
    _flyXAnim = Tween<double>(begin: -_offset, end: -screenW * 1.1).animate(
      CurvedAnimation(
        parent: _flyController,
        curve: const Cubic(0.32, 0.72, 0.0, 1.0),
      ),
    );
    _flyOpacityAnim = Tween<double>(begin: 1.0, end: 0.2).animate(
      CurvedAnimation(parent: _flyController, curve: Curves.easeOut),
    );
    _flyController.forward(from: 0.0);
    await Future.delayed(const Duration(milliseconds: 240));
    if (!_isDisposed && mounted) {
      widget.onArchive();
    }
  }

  Future<void> _runDeleteOut() async {
    if (_isCollapsing || widget.onDelete == null) return;
    HapticFeedback.mediumImpact();
    if (widget.isOpen) {
      widget.onOpenChanged(false);
    }
    final screenW = MediaQuery.of(context).size.width;
    setState(() {
      _isCollapsing = true;
    });
    _flyXAnim = Tween<double>(begin: -_offset, end: -screenW * 1.1).animate(
      CurvedAnimation(
        parent: _flyController,
        curve: const Cubic(0.32, 0.72, 0.0, 1.0),
      ),
    );
    _flyOpacityAnim = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(parent: _flyController, curve: Curves.easeOut),
    );
    _flyController.forward(from: 0.0);
    await Future.delayed(const Duration(milliseconds: 220));
    if (!_isDisposed && mounted) {
      widget.onDelete?.call();
    }
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (_isCollapsing) return;
    _slideController.stop();
    _isDragging = true;
    if (!widget.isOpen) {
      widget.onOpenChanged(true);
    }
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!_isDragging || _isCollapsing) return;
    final dx = -details.delta.dx; // positive when dragging left
    double nextOffset = _offset + dx;
    if (nextOffset < 0) {
      nextOffset = 0.0;
    } else if (nextOffset > _maxDrag) {
      nextOffset = _maxDrag + (nextOffset - _maxDrag) * 0.2;
    }
    _applyOffset(nextOffset);
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (!_isDragging || _isCollapsing) return;
    _isDragging = false;
    final velocityLeft = -details.velocity.pixelsPerSecond.dx; // px/s leftward

    // 1. Past full-swipe threshold (or fast hard fling past 185px) -> Archive immediately!
    if (_archiveArmed || (_offset > 185.0 && velocityLeft > 950.0)) {
      _runArchiveOut();
      return;
    }

    // 2. Partial swipe -> Snap open to reveal Mute / Delete / Archive buttons
    if (_offset > 72.0 || (_offset > 30.0 && velocityLeft > 350.0)) {
      if (velocityLeft < -450.0) {
        _close();
      } else {
        _open();
      }
      return;
    }

    // 3. Otherwise snap cleanly closed
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final dist = _offset;
    final pArchive = _smoothstep(10.0, 68.0, dist);
    final pDelete = widget.canDelete ? _smoothstep(74.0, 134.0, dist) : 0.0;
    final pMute = widget.canDelete
        ? _smoothstep(138.0, 198.0, dist)
        : _smoothstep(74.0, 134.0, dist);

    final dimFactor = _archiveArmed ? 0.0 : 1.0;
    final muteScale = (0.35 + 0.65 * pMute) * (_archiveArmed ? 0.78 : 1.0);
    final delScale = (0.35 + 0.65 * pDelete) * (_archiveArmed ? 0.78 : 1.0);
    final archScale = 0.35 + 0.65 * pArchive;

    final double archivePillWidth = _isCollapsing && _archiveArmed
        ? 360.0
        : (_archiveArmed ? math.max(46.0, dist - 22.0) : 46.0);

    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: const Cubic(0.32, 0.72, 0.0, 1.0),
      child: _isCollapsing && _flyController.isCompleted
          ? const SizedBox(width: double.infinity, height: 0)
          : ClipRect(
              child: Stack(
                children: [
                  // RIGHT SWIPE ACTION TRAY (3 circular buttons + expanding archive pill)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black,
                      child: Stack(
                        children: [
                          // MUTE SLOT (leftmost)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            right: widget.canDelete ? 142.0 : 76.0,
                            width: 66.0,
                            child: IgnorePointer(
                              ignoring: pMute <= 0.7 || _archiveArmed,
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 180),
                                opacity: (pMute * dimFactor).clamp(0.0, 1.0),
                                child: AnimatedScale(
                                  duration: const Duration(milliseconds: 220),
                                  scale: muteScale,
                                  child: GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      _close();
                                      widget.onToggleMute();
                                    },
                                    behavior: HitTestBehavior.opaque,
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Container(
                                          width: 46,
                                          height: 46,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFFF9500),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            widget.isMuted
                                                ? Icons.volume_up_rounded
                                                : Icons.volume_off_rounded,
                                            color: Colors.white,
                                            size: 21,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          widget.isMuted ? 'Вкл. звук' : 'Без звука',
                                          maxLines: 1,
                                          style: const TextStyle(
                                            fontFamily: AppTheme.fontText,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                            color: Color(0xFFAEAEB2),
                                            letterSpacing: -0.1,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // DELETE SLOT (middle)
                          if (widget.canDelete)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 76.0,
                              width: 66.0,
                              child: IgnorePointer(
                                ignoring: pDelete <= 0.7 || _archiveArmed,
                                child: AnimatedOpacity(
                                  duration: const Duration(milliseconds: 180),
                                  opacity: (pDelete * dimFactor).clamp(0.0, 1.0),
                                  child: AnimatedScale(
                                    duration: const Duration(milliseconds: 220),
                                    scale: delScale,
                                    child: GestureDetector(
                                      onTap: _runDeleteOut,
                                      behavior: HitTestBehavior.opaque,
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 46,
                                            height: 46,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFFFF3B30),
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              Icons.delete_rounded,
                                              color: Colors.white,
                                              size: 21,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          const Text(
                                            'Удалить',
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontText,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w500,
                                              color: Color(0xFFAEAEB2),
                                              letterSpacing: -0.1,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // ARCHIVE SLOT (rightmost, morphs into wide capsule when armed)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            right: 12.0,
                            child: IgnorePointer(
                              ignoring: pArchive <= 0.5,
                              child: Opacity(
                                opacity: pArchive.clamp(0.0, 1.0),
                                child: Transform.scale(
                                  scale: archScale,
                                  alignment: Alignment.centerRight,
                                  child: GestureDetector(
                                    onTap: _runArchiveOut,
                                    behavior: HitTestBehavior.opaque,
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        AnimatedContainer(
                                          duration: const Duration(milliseconds: 320),
                                          curve: const Cubic(0.22, 1.18, 0.36, 1.0),
                                          height: 46,
                                          width: archivePillWidth,
                                          decoration: BoxDecoration(
                                            color: _archiveArmed
                                                ? const Color(0xFF7C7C82)
                                                : const Color(0xFF8E8E93),
                                            borderRadius: BorderRadius.circular(23),
                                          ),
                                          alignment: Alignment.centerLeft,
                                          child: SizedBox(
                                            width: 46,
                                            height: 46,
                                            child: AnimatedScale(
                                              duration: const Duration(milliseconds: 280),
                                              curve: const Cubic(0.22, 1.3, 0.36, 1.0),
                                              scale: _archiveArmed ? 1.12 : 1.0,
                                              child: AnimatedRotation(
                                                duration: const Duration(milliseconds: 260),
                                                curve: const Cubic(0.22, 1.35, 0.36, 1.0),
                                                turns: _archiveArmed ? -0.025 : 0.0,
                                                child: Icon(
                                                  widget.isArchived
                                                      ? Icons.unarchive_rounded
                                                      : Icons.archive_rounded,
                                                  color: Colors.white,
                                                  size: 21,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        AnimatedContainer(
                                          duration: const Duration(milliseconds: 200),
                                          height: _archiveArmed ? 0 : 18,
                                          child: AnimatedOpacity(
                                            duration: const Duration(milliseconds: 180),
                                            opacity: _archiveArmed ? 0.0 : 1.0,
                                            child: SizedBox(
                                              width: 46,
                                              child: Padding(
                                                padding: const EdgeInsets.only(top: 4),
                                                child: Text(
                                                  widget.isArchived ? 'Достать' : 'В архив',
                                                  maxLines: 1,
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(
                                                    fontFamily: AppTheme.fontText,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w500,
                                                    color: Color(0xFFAEAEB2),
                                                    letterSpacing: -0.1,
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
                        ],
                      ),
                    ),
                  ),

                  // FOREGROUND SLIDING CHAT ROW
                  AnimatedBuilder(
                    animation: _flyController,
                    builder: (context, child) {
                      final tx = _isCollapsing ? _flyXAnim.value : -dist;
                      final op = _isCollapsing ? _flyOpacityAnim.value : 1.0;
                      return Opacity(
                        opacity: op,
                        child: Transform.translate(
                          offset: Offset(tx, 0),
                          child: child,
                        ),
                      );
                    },
                    child: GestureDetector(
                      onHorizontalDragStart: _onHorizontalDragStart,
                      onHorizontalDragUpdate: _onHorizontalDragUpdate,
                      onHorizontalDragEnd: _onHorizontalDragEnd,
                      onTap: () {
                        if (_offset > 2.0) {
                          _close();
                        } else {
                          widget.onTap();
                        }
                      },
                      onLongPress: () {
                        if (_offset > 2.0) {
                          _close();
                        } else {
                          widget.onLongPress();
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: dist > 2.0
                              ? const BorderRadius.horizontal(
                                  right: Radius.circular(18),
                                )
                              : BorderRadius.zero,
                          boxShadow: dist > 2.0
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.45),
                                    blurRadius: 16,
                                    offset: const Offset(4, 0),
                                  ),
                                ]
                              : null,
                        ),
                        child: IgnorePointer(
                          ignoring: dist > 2.0,
                          child: widget.child,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

