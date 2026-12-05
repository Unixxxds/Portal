import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// Real Damped Harmonic Oscillator Spring (1:1 port from HTML reference)
class _VoiceSpring {
  double x;
  double target;
  double v = 0;
  double k;
  double d;
  final double m = 1.0;

  _VoiceSpring(double value, [this.k = 320, this.d = 24])
      : x = value,
        target = value;

  void set(double newTarget, [double? stiffness, double? damping]) {
    target = newTarget;
    if (stiffness != null) k = stiffness;
    if (damping != null) d = damping;
  }

  void snap(double value) {
    x = value;
    target = value;
    v = 0;
  }

  double step(double dt) {
    const steps = 2;
    final h = math.min(dt, 0.04) / steps;
    for (int i = 0; i < steps; i++) {
      final force = -k * (x - target) - d * v;
      final a = force / m;
      v += a * h;
      x += v * h;
    }
    if (v.abs() < 0.0005 && (x - target).abs() < 0.0005) {
      x = target;
      v = 0;
    }
    return x;
  }
}

enum _RecState { idle, pressing, recording, locked }

enum _DragAxis { x, y }

class VoiceRecordComposer extends StatefulWidget {
  final TextEditingController textController;
  final FocusNode textFocusNode;
  final ValueChanged<String>? onTextChanged;
  final EditableTextContextMenuBuilder? contextMenuBuilder;
  final bool hasText;
  final bool showEmojiPicker;
  final ValueListenable<double> pickerProgress;
  final VoidCallback onAttachTap;
  final VoidCallback onEmojiToggle;
  final VoidCallback onSendText;
  final Widget sendButton;
  final Future<bool> Function() onStartRecording;
  final Future<void> Function() onPauseRecording;
  final Future<void> Function() onResumeRecording;
  final Future<void> Function({required bool send, required int elapsedMs}) onStopRecording;

  const VoiceRecordComposer({
    super.key,
    required this.textController,
    required this.textFocusNode,
    this.onTextChanged,
    this.contextMenuBuilder,
    required this.hasText,
    required this.showEmojiPicker,
    required this.pickerProgress,
    required this.onAttachTap,
    required this.onEmojiToggle,
    required this.onSendText,
    required this.sendButton,
    required this.onStartRecording,
    required this.onPauseRecording,
    required this.onResumeRecording,
    required this.onStopRecording,
  });

  @override
  State<VoiceRecordComposer> createState() => _VoiceRecordComposerState();
}

class _VoiceRecordComposerState extends State<VoiceRecordComposer>
    with TickerProviderStateMixin {
  static const int _holdThresholdMs = 195;
  static const int _blueFlashMs = 145;
  static const double _cancelDist = 122.0;
  static const double _lockDist = 104.0;

  final LayerLink _rowLink = LayerLink();
  OverlayEntry? _overlayEntry;

  late final Ticker _physicsTicker;
  late final AnimationController _shimmerController;
  Duration _lastTickElapsed = Duration.zero;
  double _nowSec = 0;

  _RecState _state = _RecState.idle;
  bool _isPaused = false;
  bool _blueFlash = false;
  int? _activePointerId;
  Offset _startGlobalPos = Offset.zero;
  _DragAxis? _dragAxis;
  double _dragX = 0;
  double _dragY = 0;
  double _lockProgress = 0;

  Timer? _pressTimer;
  Timer? _blueFlashTimer;
  final Stopwatch _recStopwatch = Stopwatch();
  int _recAccumMs = 0;

  // Physics Springs (exact coefficients from reference)
  final _sMicIdleScale = _VoiceSpring(1, 460, 26);
  final _sMicIdleOpacity = _VoiceSpring(1, 520, 34);

  final _sAttachX = _VoiceSpring(0, 360, 28);
  final _sAttachScale = _VoiceSpring(1, 360, 28);
  final _sAttachOpacity = _VoiceSpring(1, 400, 30);

  final _sPillLeft = _VoiceSpring(52, 340, 28);
  final _sPillRight = _VoiceSpring(52, 340, 28);
  final _sIdleOpacity = _VoiceSpring(1, 420, 32);
  final _sRecOpacity = _VoiceSpring(0, 380, 30);

  final _sOrbScale = _VoiceSpring(0.45, 350, 21);
  final _sOrbOpacity = _VoiceSpring(0, 520, 34);
  final _sOrbX = _VoiceSpring(0, 420, 30);
  final _sOrbY = _VoiceSpring(0, 380, 26);

  final _sMicIconScale = _VoiceSpring(1, 380, 24);
  final _sSendIconScale = _VoiceSpring(0, 360, 22);

  final _sLockY = _VoiceSpring(58, 300, 22);
  final _sLockScale = _VoiceSpring(0.45, 320, 22);
  final _sLockOpacity = _VoiceSpring(0, 420, 30);
  final _sLockHeight = _VoiceSpring(78, 360, 26);
  final _sLockRotate = _VoiceSpring(0, 320, 22);

  final _sHintX = _VoiceSpring(26, 320, 26);
  final _sHintY = _VoiceSpring(0, 340, 26);
  final _sHintOpacity = _VoiceSpring(0, 360, 28);

  final _sCancelBtnY = _VoiceSpring(16, 340, 26);
  final _sCancelBtnOpacity = _VoiceSpring(0, 360, 28);

  final _sPauseY = _VoiceSpring(42, 320, 21);
  final _sPauseScale = _VoiceSpring(0.4, 340, 21);
  final _sPauseOpacity = _VoiceSpring(0, 420, 30);

  // Computed frame values
  double _micIdleScale = 1;
  double _micIdleOpacity = 1;
  double _attachX = 0;
  double _attachScale = 1;
  double _attachOpacity = 1;
  double _pillLeft = 52;
  double _pillRight = 52;
  double _idleOpacity = 1;
  double _recOpacity = 0;
  double _orbScale = 0.45;
  double _orbOpacity = 0;
  double _orbX = 0;
  double _orbY = 0;
  double _micIconScale = 1;
  double _sendIconScale = 0;
  double _lockY = 58;
  double _lockScale = 0.45;
  double _lockOpacity = 0;
  double _lockHeight = 78;
  double _lockRotate = 0;
  double _hintX = 26;
  double _hintY = 0;
  double _hintOpacity = 0;
  double _cancelBtnY = 16;
  double _cancelBtnOpacity = 0;
  double _pauseY = 42;
  double _pauseScale = 0.4;
  double _pauseOpacity = 0;
  double _auraScale = 0.45;
  double _auraOpacity = 0;
  double _recDotOpacity = 1;
  String _formattedTimer = '0:00,00';

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2100),
    )..repeat();
    _physicsTicker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _clearHoldTimers();
    _removeOverlay();
    _physicsTicker.dispose();
    _shimmerController.dispose();
    super.dispose();
  }

  void _clearHoldTimers() {
    _pressTimer?.cancel();
    _pressTimer = null;
    _blueFlashTimer?.cancel();
    _blueFlashTimer = null;
  }

  void _ensureOverlay() {
    if (_overlayEntry != null || !mounted) return;
    _overlayEntry = OverlayEntry(
      builder: (_) => _buildFloatingOverlay(),
    );
    Overlay.of(context, rootOverlay: true).insert(_overlayEntry!);
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTickElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastTickElapsed).inMicroseconds / 1000000.0;
    _lastTickElapsed = elapsed;
    _nowSec = elapsed.inMicroseconds / 1000000.0;

    final safeDt = dt <= 0 ? 0.016 : dt;

    _micIdleScale = _sMicIdleScale.step(safeDt);
    _micIdleOpacity = _sMicIdleOpacity.step(safeDt);

    _attachX = _sAttachX.step(safeDt);
    _attachScale = _sAttachScale.step(safeDt);
    _attachOpacity = _sAttachOpacity.step(safeDt);

    _pillLeft = _sPillLeft.step(safeDt);
    _pillRight = _sPillRight.step(safeDt);
    _idleOpacity = _sIdleOpacity.step(safeDt);
    _recOpacity = _sRecOpacity.step(safeDt);

    _orbScale = _sOrbScale.step(safeDt);
    _orbOpacity = _sOrbOpacity.step(safeDt);
    _orbX = _sOrbX.step(safeDt);
    _orbY = _sOrbY.step(safeDt);

    _micIconScale = _sMicIconScale.step(safeDt);
    _sendIconScale = _sSendIconScale.step(safeDt);

    _lockY = _sLockY.step(safeDt);
    _lockScale = _sLockScale.step(safeDt);
    _lockOpacity = _sLockOpacity.step(safeDt);
    _lockHeight = _sLockHeight.step(safeDt);
    _lockRotate = _sLockRotate.step(safeDt);

    _hintX = _sHintX.step(safeDt);
    _hintY = _sHintY.step(safeDt);
    _hintOpacity = _sHintOpacity.step(safeDt);

    _cancelBtnY = _sCancelBtnY.step(safeDt);
    _cancelBtnOpacity = _sCancelBtnOpacity.step(safeDt);

    _pauseY = _sPauseY.step(safeDt);
    _pauseScale = _sPauseScale.step(safeDt);
    _pauseOpacity = _sPauseOpacity.step(safeDt);

    if (_state == _RecState.recording || _state == _RecState.locked) {
      final elapsedMs = _isPaused ? _recAccumMs : _recAccumMs + _recStopwatch.elapsedMilliseconds;
      _formattedTimer = _formatTime(elapsedMs);

      if (!_isPaused) {
        final dotWave = 0.5 + 0.5 * math.cos((elapsedMs / 1150.0) * math.pi * 2);
        _recDotOpacity = 0.18 + 0.82 * dotWave;

        final t = _nowSec;
        final voiceAmp = 0.5 +
            0.24 * math.sin(t * 5.3) +
            0.16 * math.sin(t * 11.7 + 1.1) +
            0.10 * math.cos(t * 17.3);
        final activeMult = _state == _RecState.recording ? 0.16 : 0.09;
        _auraScale = _orbScale * (1.03 + voiceAmp * activeMult);
        _auraOpacity = _orbOpacity * (_state == _RecState.recording ? 0.85 : 0.45);
      } else {
        _recDotOpacity = 0.35;
        _auraScale = _orbScale;
        _auraOpacity = 0;
      }
    } else {
      _auraScale = _orbScale;
      _auraOpacity = 0;
    }

    // Remove overlay once idle collapse finishes
    if (_state == _RecState.idle &&
        _overlayEntry != null &&
        _orbOpacity <= 0.005 &&
        _lockOpacity <= 0.005 &&
        _pauseOpacity <= 0.005) {
      _removeOverlay();
    }

    if (mounted) {
      setState(() {});
      _overlayEntry?.markNeedsBuild();
    }
  }

  String _formatTime(int ms) {
    final totalSec = ms ~/ 1000;
    final mins = totalSec ~/ 60;
    final secs = totalSec % 60;
    final centis = (ms % 1000) ~/ 10;
    final secStr = secs < 10 ? '0$secs' : '$secs';
    final cenStr = centis < 10 ? '0$centis' : '$centis';
    return '$mins:$secStr,$cenStr';
  }

  void _enterPressing(PointerDownEvent e) {
    if (_state != _RecState.idle || widget.hasText) return;
    _state = _RecState.pressing;
    _activePointerId = e.pointer;
    _startGlobalPos = e.position;
    _dragAxis = null;
    _dragX = 0;
    _dragY = 0;
    _lockProgress = 0;
    _blueFlash = false;

    _sMicIdleScale.set(1.36, 460, 24);

    _blueFlashTimer = Timer(const Duration(milliseconds: _blueFlashMs), () {
      if (_state != _RecState.pressing || !mounted) return;
      _sMicIdleScale.set(1.04, 520, 28);
      setState(() => _blueFlash = true);
    });

    _pressTimer = Timer(const Duration(milliseconds: _holdThresholdMs), () {
      if (_state != _RecState.pressing || !mounted) return;
      _enterRecording();
    });
  }

  Future<void> _enterRecording() async {
    _state = _RecState.recording;
    _isPaused = false;
    _blueFlash = false;
    _recAccumMs = 0;
    _recStopwatch
      ..reset()
      ..start();
    _formattedTimer = '0:00,00';
    _lockProgress = 0;

    _ensureOverlay();

    // Origin morph: blue orb starts directly from 44px mic button size (44/98 ≈ 0.45)
    _sOrbScale.snap(0.45);
    _sOrbX.snap(0);
    _sOrbY.snap(0);
    _sOrbOpacity.snap(1);

    _sOrbScale.set(1.0, 350, 20);
    _sMicIdleOpacity.set(0, 620, 38);
    _sMicIdleScale.set(1.0, 420, 28);

    _sMicIconScale.snap(0.72);
    _sMicIconScale.set(1.0, 360, 22);
    _sSendIconScale.snap(0);

    _sAttachX.set(-54, 340, 26);
    _sAttachScale.set(0.55, 340, 26);
    _sAttachOpacity.set(0, 400, 30);

    _sPillLeft.set(0, 330, 27);
    _sPillRight.set(34, 330, 27);

    _sIdleOpacity.set(0, 480, 32);
    _sRecOpacity.set(1, 360, 28);

    _sHintX.snap(30);
    _sHintY.snap(0);
    _sHintX.set(0, 300, 24);
    _sHintY.set(0, 340, 26);
    _sHintOpacity.set(1, 340, 28);

    _sCancelBtnY.snap(16);
    _sCancelBtnOpacity.snap(0);

    _sLockY.snap(64);
    _sLockScale.snap(0.42);
    _sLockHeight.snap(78);
    _sLockRotate.snap(0);
    _sLockOpacity.snap(0);

    _sLockY.set(0, 280, 20);
    _sLockScale.set(1, 310, 21);
    _sLockOpacity.set(1, 420, 28);

    _sPauseOpacity.snap(0);
    _sPauseScale.snap(0.4);
    _sPauseY.snap(42);

    HapticFeedback.mediumImpact();

    final started = await widget.onStartRecording();
    if (!started && mounted && _state == _RecState.recording) {
      _returnToIdle(mode: 'cancel', stopAudio: false);
    }
  }

  void _enterLocked() {
    if (_state != _RecState.recording) return;
    _state = _RecState.locked;
    _isPaused = false;
    _lockProgress = 1;
    _activePointerId = null;

    HapticFeedback.selectionClick();

    _sLockScale.set(0.35, 360, 26);
    _sLockOpacity.set(0, 460, 32);

    _sOrbX.set(0, 340, 24);
    _sOrbY.set(0, 320, 22);
    _sOrbScale.set(0.84, 330, 22);

    _sMicIconScale.set(0, 420, 28);
    _sSendIconScale.snap(0.2);
    _sSendIconScale.set(1, 320, 19);

    _sHintY.set(-16, 340, 26);
    _sHintOpacity.set(0, 420, 30);

    _sCancelBtnY.snap(16);
    _sCancelBtnY.set(0, 320, 24);
    _sCancelBtnOpacity.set(1, 340, 26);

    _sPauseY.snap(38);
    _sPauseScale.snap(0.42);
    _sPauseOpacity.snap(0);
    _sPauseY.set(0, 300, 20);
    _sPauseScale.set(1, 320, 20);
    _sPauseOpacity.set(1, 400, 28);
  }

  void _returnToIdle({required String mode, bool stopAudio = true}) {
    _clearHoldTimers();
    final prevState = _state;
    final elapsedMs = _isPaused ? _recAccumMs : _recAccumMs + _recStopwatch.elapsedMilliseconds;
    _recStopwatch.stop();

    _state = _RecState.idle;
    _isPaused = false;
    _blueFlash = false;
    _dragAxis = null;
    _dragX = 0;
    _dragY = 0;
    _lockProgress = 0;
    _activePointerId = null;

    if (mode == 'cancel') {
      _sOrbScale.set(0.08, 420, 28);
      _sOrbOpacity.set(0, 520, 34);
    } else if (mode == 'send') {
      _sOrbX.set(0, 380, 28);
      _sOrbY.set(0, 380, 28);
      _sOrbScale.set(0.44, 420, 28);
      _sOrbOpacity.set(0, 520, 34);
    } else {
      _sOrbOpacity.set(0, 520, 34);
    }

    _sMicIdleOpacity.set(1, 460, 30);
    _sMicIdleScale.set(1, 420, 24);

    _sAttachX.set(0, 330, 25);
    _sAttachScale.set(1, 330, 25);
    _sAttachOpacity.set(1, 380, 28);

    _sPillLeft.set(52, 330, 26);
    _sPillRight.set(52, 330, 26);

    _sIdleOpacity.set(1, 360, 28);
    _sRecOpacity.set(0, 460, 32);

    _sLockY.set(56, 360, 28);
    _sLockScale.set(0.45, 360, 28);
    _sLockOpacity.set(0, 480, 32);
    _sLockHeight.set(78, 360, 28);
    _sLockRotate.set(0, 360, 28);

    _sPauseY.set(36, 380, 28);
    _sPauseScale.set(0.4, 380, 28);
    _sPauseOpacity.set(0, 480, 32);

    _sHintOpacity.set(0, 460, 32);
    _sCancelBtnOpacity.set(0, 460, 32);

    if (stopAudio && (prevState == _RecState.recording || prevState == _RecState.locked)) {
      widget.onStopRecording(send: mode == 'send', elapsedMs: elapsedMs);
    } else if (mode == 'short_tap' && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Удерживайте для записи голосового сообщения'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(milliseconds: 1400),
        ),
      );
    }
  }

  void _handlePointerMove(PointerMoveEvent e) {
    if (_activePointerId == null || e.pointer != _activePointerId) return;
    if (_state != _RecState.recording) return;

    final rawDx = e.position.dx - _startGlobalPos.dx;
    final rawDy = e.position.dy - _startGlobalPos.dy;
    final dist = math.sqrt(rawDx * rawDx + rawDy * rawDy);

    if (_dragAxis == null) {
      if (dist > 10) {
        if (rawDy < -8 && rawDy.abs() >= rawDx.abs() * 0.9) {
          _dragAxis = _DragAxis.y;
        } else if (rawDx < -8 && rawDx.abs() > rawDy.abs()) {
          _dragAxis = _DragAxis.x;
        }
      }
    } else if (dist < 12) {
      _dragAxis = null;
    }

    if (_dragAxis == _DragAxis.x) {
      _dragX = rawDx.clamp(-_cancelDist - 20, 0.0);
      _dragY = 0;
      _lockProgress = 0;

      final cancelRatio = (-_dragX / _cancelDist).clamp(0.0, 1.0);

      _sOrbX.set(_dragX, 520, 34);
      _sOrbY.set(0, 420, 30);
      _sHintX.set(_dragX * 0.85, 520, 34);
      _sHintOpacity.set((1 - cancelRatio * 1.15).clamp(0.0, 1.0), 480, 32);

      _sLockOpacity.set((1 - cancelRatio * 2.2).clamp(0.0, 1.0), 420, 30);
      _sLockY.set(cancelRatio * 24, 380, 28);
      _sLockHeight.set(78, 360, 26);
      _sLockRotate.set(0, 360, 26);

      if (-_dragX >= _cancelDist) {
        HapticFeedback.lightImpact();
        _returnToIdle(mode: 'cancel');
      }
    } else if (_dragAxis == _DragAxis.y) {
      _dragY = rawDy.clamp(-_lockDist - 24, 0.0);
      _dragX = 0;
      _lockProgress = (-_dragY / _lockDist).clamp(0.0, 1.0);

      _sOrbY.set(_dragY * 0.78, 500, 34);
      _sOrbX.set(0, 420, 30);
      _sHintX.set(0, 420, 30);
      _sHintOpacity.set(1, 420, 30);

      final compressT = ((_lockProgress - 0.12) / 0.62).clamp(0.0, 1.0);
      final targetH = ui.lerpDouble(78, 40, compressT)!;
      _sLockHeight.set(targetH, 420, 28);

      final pushUp = -ui.lerpDouble(0, 14, (_lockProgress / 0.75).clamp(0.0, 1.0))!;
      final tuckT = ((_lockProgress - 0.68) / 0.32).clamp(0.0, 1.0);
      _sLockY.set(pushUp + tuckT * 10, 420, 28);
      _sLockRotate.set(tuckT * 18, 380, 24);
      _sLockScale.set(ui.lerpDouble(1, 0.72, tuckT)!, 420, 28);
      _sLockOpacity.set(ui.lerpDouble(1, 0.15, tuckT)!, 460, 30);

      if (_lockProgress >= 1.0) {
        _enterLocked();
      }
    } else {
      _dragX = rawDx * 0.25;
      _dragY = rawDy * 0.25;
      _lockProgress = 0;
      _sOrbX.set(_dragX, 460, 30);
      _sOrbY.set(_dragY, 460, 30);
      _sHintX.set(0, 360, 26);
      _sHintOpacity.set(1, 360, 26);
      _sLockHeight.set(78, 360, 26);
      _sLockY.set(0, 340, 24);
      _sLockRotate.set(0, 340, 24);
      _sLockScale.set(1, 340, 24);
      _sLockOpacity.set(1, 380, 28);
    }
  }

  void _handlePointerEnd(int pointerId) {
    if (_activePointerId == null || pointerId != _activePointerId) return;
    if (_state == _RecState.pressing) {
      _returnToIdle(mode: 'short_tap');
    } else if (_state == _RecState.recording) {
      _returnToIdle(mode: 'send');
    }
  }

  Future<void> _togglePause() async {
    if (_state != _RecState.locked) return;
    if (!_isPaused) {
      _recAccumMs += _recStopwatch.elapsedMilliseconds;
      _recStopwatch.stop();
      _isPaused = true;
      await widget.onPauseRecording();
    } else {
      _recStopwatch
        ..reset()
        ..start();
      _isPaused = false;
      await widget.onResumeRecording();
    }
    _sPauseScale.snap(0.84);
    _sPauseScale.set(1, 420, 20);
  }

  BoxDecoration _glassDecoration({double radius = 22}) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xEB2E2E33),
          Color(0xF51E1E22),
        ],
      ),
      border: Border.all(color: const Color(0x24FFFFFF), width: 1),
      boxShadow: const [
        BoxShadow(
          color: Color(0x24000000),
          blurRadius: 24,
          offset: Offset(0, 8),
        ),
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 6,
          offset: Offset(0, 2),
        ),
      ],
    );
  }

  Widget _buildFloatingOverlay() {
    // Follower anchored to bottom-right of 44px composerRow with +27px padding
    // so 98x98 orb centered at (right: 22, bottom: 22) sits cleanly at (right: 0, bottom: 0).
    const double pad = 27.0;
    const double overlayW = 126.0;
    const double overlayH = 220.0;

    final shackleCloseT = ((_lockProgress - 0.42) / 0.30).clamp(0.0, 1.0);
    final iconShiftY = ui.lerpDouble(0, -1, ((78 - _lockHeight) / 38).clamp(0.0, 1.0))!;
    final chevBob = math.sin(_nowSec * 4.5) * 2.4;
    final chevFade = (1 - _lockProgress * 2.2).clamp(0.0, 1.0);

    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          CompositedTransformFollower(
            link: _rowLink,
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomRight,
            followerAnchor: Alignment.bottomRight,
            offset: const Offset(pad, pad),
            child: SizedBox(
              width: overlayW,
              height: overlayH,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Lock capsule (right: 2 + 27 = 29, bottom: 92 + 27 = 119)
                  Positioned(
                    right: 29,
                    bottom: 119,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: _lockOpacity.clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, _lockY),
                          child: Transform.rotate(
                            angle: _lockRotate * math.pi / 180,
                            child: Transform.scale(
                              scale: math.max(0.0, _lockScale),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: BackdropFilter(
                                  filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                                  child: Container(
                                    width: 40,
                                    height: _lockHeight.clamp(40.0, 90.0),
                                    padding: const EdgeInsets.only(top: 10),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(20),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Color(0xB8565A62),
                                          Color(0xD134373E),
                                        ],
                                      ),
                                      border: Border.all(
                                        color: const Color(0x47FFFFFF),
                                        width: 1,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x29000000),
                                          blurRadius: 22,
                                          offset: Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Transform.translate(
                                          offset: Offset(0, iconShiftY),
                                          child: CustomPaint(
                                            size: const Size(20, 22),
                                            painter: _AnimatedLockPainter(
                                              closeT: shackleCloseT,
                                            ),
                                          ),
                                        ),
                                        if (_lockHeight > 54) ...[
                                          const SizedBox(height: 12),
                                          Opacity(
                                            opacity: chevFade,
                                            child: Transform.translate(
                                              offset: Offset(0, chevBob - _lockProgress * 12),
                                              child: const Icon(
                                                Icons.keyboard_arrow_up_rounded,
                                                color: Color(0xE0FFFFFF),
                                                size: 16,
                                              ),
                                            ),
                                          ),
                                        ],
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
                  ),

                  // Pause button (right: 29, bottom: 84 + 27 = 111)
                  Positioned(
                    right: 29,
                    bottom: 111,
                    child: IgnorePointer(
                      ignoring: _state != _RecState.locked,
                      child: Opacity(
                        opacity: _pauseOpacity.clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, _pauseY),
                          child: Transform.scale(
                            scale: math.max(0.0, _pauseScale),
                            child: GestureDetector(
                              onTap: _togglePause,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: BackdropFilter(
                                  filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                                  child: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(20),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Color(0xC74E525A),
                                          Color(0xE02E3036),
                                        ],
                                      ),
                                      border: Border.all(
                                        color: const Color(0x42FFFFFF),
                                        width: 1,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x29000000),
                                          blurRadius: 20,
                                          offset: Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: _isPaused
                                          ? Container(
                                              width: 10,
                                              height: 10,
                                              decoration: const BoxDecoration(
                                                color: Color(0xFFEB0C4A),
                                                shape: BoxShape.circle,
                                              ),
                                            )
                                          : Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  width: 3.4,
                                                  height: 12,
                                                  decoration: BoxDecoration(
                                                    color: Colors.white,
                                                    borderRadius: BorderRadius.circular(1.5),
                                                  ),
                                                ),
                                                const SizedBox(width: 3.2),
                                                Container(
                                                  width: 3.4,
                                                  height: 12,
                                                  decoration: BoxDecoration(
                                                    color: Colors.white,
                                                    borderRadius: BorderRadius.circular(1.5),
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
                    ),
                  ),

                  // Voice Amplitude Aura (centered on orb at right: 0, bottom: 0)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: _auraOpacity.clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(_orbX, _orbY),
                          child: Transform.scale(
                            scale: math.max(0.0, _auraScale),
                            child: Container(
                              width: 98,
                              height: 98,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0x383B7AF0),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Large Blue Recording / Send Orb (98x98)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      ignoring: _state != _RecState.locked,
                      child: Opacity(
                        opacity: _orbOpacity.clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(_orbX, _orbY),
                          child: Transform.scale(
                            scale: math.max(0.0, _orbScale),
                            child: GestureDetector(
                              onTap: () {
                                if (_state == _RecState.locked) {
                                  HapticFeedback.lightImpact();
                                  _returnToIdle(mode: 'send');
                                }
                              },
                              child: Container(
                                width: 98,
                                height: 98,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFF3B7AF0),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Color(0x613B7AF0),
                                      blurRadius: 28,
                                      offset: Offset(0, 8),
                                    ),
                                    BoxShadow(
                                      color: Color(0x3D3B7AF0),
                                      blurRadius: 8,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Opacity(
                                      opacity: _micIconScale.clamp(0.0, 1.0),
                                      child: Transform.scale(
                                        scale: math.max(0.0, _micIconScale),
                                        child: const Icon(
                                          Icons.mic_none_rounded,
                                          color: Colors.white,
                                          size: 32,
                                        ),
                                      ),
                                    ),
                                    Opacity(
                                      opacity: _sendIconScale.clamp(0.0, 1.0),
                                      child: Transform.scale(
                                        scale: math.max(0.0, _sendIconScale),
                                        child: const Padding(
                                          padding: EdgeInsets.only(left: 2, bottom: 1),
                                          child: Icon(
                                            Icons.send_rounded,
                                            color: Colors.white,
                                            size: 28,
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
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLocked = _state == _RecState.locked;
    final isIdleOrPressing = _state == _RecState.idle || _state == _RecState.pressing;

    return CompositedTransformTarget(
      link: _rowLink,
      child: SizedBox(
        height: 44,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // 1. Left Paperclip Attach Button (44x44)
                Positioned(
                  left: 0,
                  top: 0,
                  child: IgnorePointer(
                    ignoring: !isIdleOrPressing,
                    child: Opacity(
                      opacity: _attachOpacity.clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(_attachX, 0),
                        child: Transform.scale(
                          scale: math.max(0.0, _attachScale),
                          child: GestureDetector(
                            onTap: widget.onAttachTap,
                            child: ValueListenableBuilder<double>(
                              valueListenable: widget.pickerProgress,
                              builder: (context, progress, _) {
                                final t = (progress * 4.0).clamp(0.0, 1.0);
                                final btnFade = 1.0 - t;
                                final btnScale = 1.0 - (0.18 * t);
                                final rotateAngle = -math.pi / 4 * (1.0 - t);
                                return Opacity(
                                  opacity: btnFade,
                                  child: Transform.scale(
                                    scale: btnScale,
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: _glassDecoration(radius: 22),
                                      child: Center(
                                        child: Transform.rotate(
                                          angle: rotateAngle,
                                          child: const Icon(
                                            Icons.attach_file_rounded,
                                            color: Colors.white,
                                            size: 21,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 2. Center Input Pill (expands leftward over attach button during recording)
                Positioned(
                  top: 0,
                  left: _pillLeft,
                  right: _pillRight,
                  height: 44,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      decoration: _glassDecoration(radius: 22),
                      child: Stack(
                        children: [
                          // Idle content: TextField + Emoji/Sticker button
                          Positioned.fill(
                            child: IgnorePointer(
                              ignoring: !isIdleOrPressing,
                              child: Opacity(
                                opacity: _idleOpacity.clamp(0.0, 1.0),
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 16, right: 8),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: widget.textController,
                                          focusNode: widget.textFocusNode,
                                          onChanged: widget.onTextChanged,
                                          contextMenuBuilder: widget.contextMenuBuilder,
                                          keyboardType: TextInputType.multiline,
                                          textCapitalization: TextCapitalization.sentences,
                                          minLines: 1,
                                          maxLines: 6,
                                          textInputAction: TextInputAction.newline,
                                          scrollPhysics: const BouncingScrollPhysics(),
                                          textAlignVertical: TextAlignVertical.center,
                                          style: const TextStyle(
                                            fontFamily: AppTheme.fontText,
                                            color: Colors.white,
                                            fontSize: 16,
                                          ),
                                          decoration: const InputDecoration(
                                            hintText: 'Сообщение',
                                            hintStyle: TextStyle(
                                              fontFamily: AppTheme.fontText,
                                              color: Color(0xFF8E8E93),
                                              fontSize: 16,
                                            ),
                                            border: InputBorder.none,
                                            isDense: true,
                                            contentPadding: EdgeInsets.symmetric(vertical: 10),
                                          ),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: widget.onEmojiToggle,
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Icon(
                                            widget.showEmojiPicker
                                                ? Icons.keyboard_rounded
                                                : Icons.emoji_emotions_outlined,
                                            color: widget.showEmojiPicker
                                                ? const Color(0xFF3B7AF0)
                                                : const Color(0xFF8E8E93),
                                            size: 22,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Recording / Locked content
                          Positioned.fill(
                            child: IgnorePointer(
                              ignoring: !isLocked,
                              child: Opacity(
                                opacity: _recOpacity.clamp(0.0, 1.0),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                    // Red dot + tabular timer
                                    Opacity(
                                      opacity: _recDotOpacity.clamp(0.0, 1.0),
                                      child: Container(
                                        width: 9,
                                        height: 9,
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Color(0xFFEB0C4A),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Color(0x8CEB0C4A),
                                              blurRadius: 8,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    SizedBox(
                                      width: 66,
                                      child: Text(
                                        _formattedTimer,
                                        style: const TextStyle(
                                          fontFamily: AppTheme.fontText,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w400,
                                          color: Colors.white,
                                          letterSpacing: -0.2,
                                          fontFeatures: [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ),

                                    // Center slot: "< Влево — отмена" OR "Отмена" button
                                    Expanded(
                                      child: ClipRect(
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            IgnorePointer(
                                              child: Opacity(
                                                opacity: _hintOpacity.clamp(0.0, 1.0),
                                                child: Transform.translate(
                                                  offset: Offset(_hintX, _hintY),
                                                  child: Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      const Icon(
                                                        Icons.chevron_left_rounded,
                                                        color: Color(0xD9FFFFFF),
                                                        size: 18,
                                                      ),
                                                      const SizedBox(width: 2),
                                                      AnimatedBuilder(
                                                        animation: _shimmerController,
                                                        builder: (context, _) {
                                                          final pos = 1.2 - _shimmerController.value * 2.4;
                                                          return ShaderMask(
                                                            shaderCallback: (bounds) {
                                                              return LinearGradient(
                                                                begin: Alignment(pos - 0.5, 0),
                                                                end: Alignment(pos + 0.5, 0),
                                                                colors: const [
                                                                  Color(0x94FFFFFF),
                                                                  Color(0xFAFFFFFF),
                                                                  Color(0x94FFFFFF),
                                                                ],
                                                              ).createShader(bounds);
                                                            },
                                                            child: const Text(
                                                              'Влево — отмена',
                                                              style: TextStyle(
                                                                fontFamily: AppTheme.fontText,
                                                                fontSize: 15,
                                                                fontWeight: FontWeight.w400,
                                                                letterSpacing: -0.2,
                                                                color: Colors.white,
                                                              ),
                                                            ),
                                                          );
                                                        },
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),

                                            // Locked Cancel Button
                                            IgnorePointer(
                                              ignoring: !isLocked,
                                              child: Opacity(
                                                opacity: _cancelBtnOpacity.clamp(0.0, 1.0),
                                                child: Transform.translate(
                                                  offset: Offset(0, _cancelBtnY),
                                                  child: GestureDetector(
                                                    onTap: () {
                                                      if (_state == _RecState.locked) {
                                                        HapticFeedback.lightImpact();
                                                        _returnToIdle(mode: 'cancel');
                                                      }
                                                    },
                                                    child: const Padding(
                                                      padding: EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 6,
                                                      ),
                                                      child: Text(
                                                        'Отмена',
                                                        style: TextStyle(
                                                          fontFamily: AppTheme.fontText,
                                                          fontSize: 16.5,
                                                          fontWeight: FontWeight.w400,
                                                          letterSpacing: -0.2,
                                                          color: Color(0xFF3B7AF0),
                                                        ),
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
                                    const SizedBox(width: 10),
                                  ],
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

                // 3. Right Button: Send button (when hasText) OR Mic Idle Button (with raw pointer physics)
                Positioned(
                  right: 0,
                  top: 0,
                  child: widget.hasText && _state == _RecState.idle
                      ? SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(child: widget.sendButton),
                        )
                      : Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: _enterPressing,
                          onPointerMove: _handlePointerMove,
                          onPointerUp: (e) => _handlePointerEnd(e.pointer),
                          onPointerCancel: (e) => _handlePointerEnd(e.pointer),
                          child: Opacity(
                            opacity: _micIdleOpacity.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: math.max(0.0, _micIdleScale),
                              child: Container(
                                width: 44,
                                height: 44,
                                decoration: _glassDecoration(radius: 22),
                                child: Center(
                                  child: Icon(
                                    Icons.mic_none_rounded,
                                    color: _blueFlash
                                        ? const Color(0xFF3B7AF0)
                                        : Colors.white,
                                    size: 22,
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
        ),
      ),
    );
  }
}

class _AnimatedLockPainter extends CustomPainter {
  final double closeT;

  _AnimatedLockPainter({required this.closeT});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final sx = size.width / 22.0;
    final sy = size.height / 24.0;
    canvas.scale(sx, sy);

    // Animated shackle: moves down 2.8 units when locking
    canvas.save();
    canvas.translate(0, closeT * 2.8);
    final shacklePath = Path()
      ..moveTo(6.5, 10.5)
      ..lineTo(6.5, 6.5)
      ..arcToPoint(
        const Offset(15.5, 6.5),
        radius: const Radius.circular(4.5),
        clockwise: true,
      )
      ..lineTo(15.5, 7.7);
    canvas.drawPath(shacklePath, paint);
    canvas.restore();

    // Lock body
    final bodyRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(4, 10.5, 14, 10.5),
      const Radius.circular(3),
    );
    canvas.drawRRect(bodyRect, paint);
  }

  @override
  bool shouldRepaint(_AnimatedLockPainter oldDelegate) =>
      oldDelegate.closeT != closeT;
}
