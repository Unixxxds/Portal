import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/chat.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../services/api_service.dart';
import '../screens/chat_screen.dart';
import '../theme.dart';
import 'avatar_widget.dart';
import 'badges.dart';
import 'telegram_chat_route.dart';

/// Exact Telegram-style rounded Sparks balance pill with slot-dispense 3D card animation.
class SparksBalancePill extends StatefulWidget {
  final int sparks;
  final String holderName;
  final String walletAddress;
  final bool isOwnProfile;
  final int? holderUserId;
  final String holderUsername;
  final String holderAvatar;
  final String holderVerification;

  const SparksBalancePill({
    super.key,
    required this.sparks,
    required this.holderName,
    this.walletAddress = '',
    this.isOwnProfile = false,
    this.holderUserId,
    this.holderUsername = '',
    this.holderAvatar = '',
    this.holderVerification = 'none',
  });

  static String formatSparks(int sparks) {
    if (sparks <= 0) return '0';
    return sparks.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]} ',
    );
  }

  @override
  State<SparksBalancePill> createState() => _SparksBalancePillState();
}

class _SparksBalancePillState extends State<SparksBalancePill> {
  final GlobalKey _pillKey = GlobalKey();
  bool _isPressed = false;
  bool _isDispensing = false;

  Future<void> _openCard() async {
    if (_isDispensing) return;
    final box = _pillKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    final topLeft = box.localToGlobal(Offset.zero);
    final pillRect = topLeft & box.size;

    HapticFeedback.lightImpact();
    setState(() {
      _isPressed = false;
      _isDispensing = true;
    });

    final resultChat = await Navigator.of(context, rootNavigator: true).push<Chat?>(
      PageRouteBuilder<Chat?>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (routeContext, _, __) {
          return _SparksCardOverlay(
            pillRect: pillRect,
            sparks: widget.sparks,
            holderName: widget.holderName,
            walletAddress: widget.walletAddress,
            isOwnProfile: widget.isOwnProfile,
            holderUserId: widget.holderUserId,
            holderUsername: widget.holderUsername,
            holderAvatar: widget.holderAvatar,
            holderVerification: widget.holderVerification,
          );
        },
      ),
    );

    if (mounted) {
      setState(() => _isDispensing = false);
      if (resultChat != null) {
        Navigator.of(context).push(
          TelegramChatRoute(
            builder: (_) => ChatScreen(
              chat: resultChat,
              showGiftConfetti: true,
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final formatted = SparksBalancePill.formatSparks(widget.sparks);

    return GestureDetector(
      key: _pillKey,
      onTapDown: _isDispensing ? null : (_) => setState(() => _isPressed = true),
      onTapUp: _isDispensing ? null : (_) => setState(() => _isPressed = false),
      onTapCancel: _isDispensing ? null : () => setState(() => _isPressed = false),
      onTap: _isDispensing ? null : _openCard,
      child: AnimatedScale(
        scale: _isPressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 150),
        curve: const Cubic(0.22, 1, 0.36, 1),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              height: 30,
              padding: const EdgeInsets.only(left: 13, right: 12),
              decoration: BoxDecoration(
                color: _isDispensing
                    ? const Color(0x99000000)
                    : const Color(0x5C000000),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: const Color(0x22FFFFFF),
                  width: 0.8,
                ),
              ),
              child: AnimatedOpacity(
                opacity: _isDispensing ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 120),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Баланс:',
                      style: TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: Color(0xB3FFFFFF),
                        letterSpacing: -0.13,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      formatted,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        letterSpacing: -0.13,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Opacity(
                      opacity: 0.58,
                      child: CustomPaint(
                        size: const Size(7, 11),
                        painter: _ChevronRightPainter(),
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

class _ChevronRightPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.125)
      ..lineTo(size.width * 0.82, size.height * 0.5)
      ..lineTo(size.width * 0.18, size.height * 0.875);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SparksCardOverlay extends StatefulWidget {
  final Rect pillRect;
  final int sparks;
  final String holderName;
  final String walletAddress;
  final bool isOwnProfile;
  final int? holderUserId;
  final String holderUsername;
  final String holderAvatar;
  final String holderVerification;

  const _SparksCardOverlay({
    required this.pillRect,
    required this.sparks,
    required this.holderName,
    required this.walletAddress,
    required this.isOwnProfile,
    this.holderUserId,
    this.holderUsername = '',
    this.holderAvatar = '',
    this.holderVerification = 'none',
  });

  @override
  State<_SparksCardOverlay> createState() => _SparksCardOverlayState();
}

enum _OverlayMode { card, enterAddress, enterAmount }

class _SparksCardOverlayState extends State<_SparksCardOverlay>
    with TickerProviderStateMixin {
  static const int _phase1Ms = 185;
  static const int _swingEndMs = 385;
  static const int _settleEndMs = 640;

  static const int _swingBackMs = 220;
  static const int _slideInMs = 180;
  static const int _closeTotalMs = _swingBackMs + _slideInMs;

  late final Ticker _ticker;
  late final AnimationController _sheenController;
  late final Animation<double> _sheenAnim;

  bool _isClosing = false;
  bool _canTilt = false;
  bool _sheenFired = false;
  Duration _animStart = Duration.zero;
  bool _hasStarted = false;

  // Current animated transform values
  double _tx = 0;
  double _ty = 0;
  double _scale = 1;
  double _rzDeg = 0;
  double _cardOpacity = 0;
  double? _clipTopPx;
  double _backdropAlpha = 0;
  double _captionAlpha = 0;

  // Interactive 3D tilt & glare
  double _tiltXDeg = 0;
  double _tiltYDeg = 0;
  Alignment _glareAlignment = const Alignment(-0.4, -0.6);

  // Toast
  bool _showToast = false;
  String _toastText = 'Адрес кошелька скопирован';
  Timer? _toastTimer;

  // Inline send flow state
  _OverlayMode _mode = _OverlayMode.card;
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final FocusNode _addressFocusNode = FocusNode();
  final FocusNode _amountFocusNode = FocusNode();
  bool _isLookingUp = false;
  bool _isSending = false;
  String? _lookupError;
  String? _sendError;
  Map<String, dynamic>? _recipient;

  // Cached geometry
  late double _cardW;
  static const double _cardH = 202.0;
  late double _pillCy;
  late double _startTx;
  late double _hiddenTy;
  late double _clearedTy;
  late double _startScale;
  late double _clearScale;

  @override
  void initState() {
    super.initState();
    _sheenController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    );
    _sheenAnim = CurvedAnimation(
      parent: _sheenController,
      curve: const Cubic(0.22, 1, 0.36, 1),
    );

    _ticker = createTicker(_onTick);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measureGeometry();
      _hasStarted = false;
      _ticker.start();
    });
  }

  void _measureGeometry() {
    final size = MediaQuery.of(context).size;
    _cardW = math.min(334.0, size.width - 44.0);

    final pillCx = widget.pillRect.center.dx;
    _pillCy = widget.pillRect.center.dy;

    final cardCx = size.width / 2;
    // Matches .slot-clip-layer padding-top: 8vh + caption offset
    final cardCy = size.height / 2 + size.height * 0.04 + 18.0;

    _startScale = math.min(0.62, (widget.pillRect.width * 0.84) / _cardH);
    _clearScale = math.min(0.67, _startScale + 0.09);

    final hiddenCenterY = _pillCy - (_cardW * _startScale) / 2 + 8.0;
    final clearedCenterY = _pillCy + (_cardW * _clearScale) / 2 + 10.0;

    _startTx = pillCx - cardCx;
    _hiddenTy = hiddenCenterY - cardCy;
    _clearedTy = clearedCenterY - cardCy;
  }

  double _clamp01(double v) => v.clamp(0.0, 1.0);
  double _lerp(double a, double b, double t) => a + (b - a) * t;

  double _easeOutCubic(double t) {
    final u = _clamp01(t);
    return 1.0 - math.pow(1.0 - u, 3).toDouble();
  }

  double _easeInOutCubic(double t) {
    final u = _clamp01(t);
    return u < 0.5
        ? 4.0 * u * u * u
        : 1.0 - math.pow(-2.0 * u + 2.0, 3).toDouble() / 2.0;
  }

  double _easeOutQuad(double t) {
    final u = _clamp01(t);
    return 1.0 - (1.0 - u) * (1.0 - u);
  }

  void _onTick(Duration elapsedTotal) {
    if (!_hasStarted) {
      _hasStarted = true;
      _animStart = elapsedTotal;
    }
    final elapsed = (elapsedTotal - _animStart).inMicroseconds / 1000.0;

    if (!_isClosing) {
      if (elapsed < _phase1Ms) {
        final p1 = _easeOutQuad(elapsed / _phase1Ms);
        _tx = _startTx;
        _ty = _lerp(_hiddenTy, _clearedTy, p1);
        _scale = _lerp(_startScale, _clearScale, p1);
        _rzDeg = -90.0;
        _clipTopPx = _pillCy;
      } else if (elapsed < _swingEndMs) {
        final p2 = (elapsed - _phase1Ms) / (_swingEndMs - _phase1Ms);
        final posE = _easeOutCubic(p2);
        final rotE = _easeInOutCubic(p2);
        _tx = _lerp(_startTx, 0.0, posE);
        _ty = _lerp(_clearedTy, 5.0, posE);
        _scale = _lerp(_clearScale, 1.016, posE);
        _rzDeg = _lerp(-90.0, 3.8, rotE);
        _clipTopPx = null;
      } else {
        final p3 = _clamp01((elapsed - _swingEndMs) / (_settleEndMs - _swingEndMs));
        final settleE = _easeOutCubic(p3);
        _tx = 0.0;
        _ty = _lerp(5.0, 0.0, settleE);
        _scale = _lerp(1.016, 1.0, settleE);
        _rzDeg = _lerp(3.8, 0.0, settleE);
        _clipTopPx = null;

        if (!_sheenFired) {
          _sheenFired = true;
          _sheenController.forward(from: 0.0);
        }
      }

      _backdropAlpha = _easeOutCubic((elapsed - 345.0) / 275.0);
      _captionAlpha = _easeOutCubic((elapsed - 365.0) / 255.0);
      _cardOpacity = 1.0;

      if (elapsed >= _settleEndMs) {
        _tx = 0.0;
        _ty = 0.0;
        _scale = 1.0;
        _rzDeg = 0.0;
        _clipTopPx = null;
        _backdropAlpha = 1.0;
        _captionAlpha = 1.0;
        _canTilt = true;
        _ticker.stop();
      }
      setState(() {});
    } else {
      if (elapsed < _swingBackMs) {
        final p = _easeInOutCubic(elapsed / _swingBackMs);
        _tx = _lerp(0.0, _startTx, p);
        _ty = _lerp(0.0, _clearedTy, p);
        _scale = _lerp(1.0, _clearScale, p);
        _rzDeg = _lerp(0.0, -90.0, p);
        _clipTopPx = null;
      } else {
        final p = _easeInOutCubic((elapsed - _swingBackMs) / _slideInMs);
        _tx = _startTx;
        _ty = _lerp(_clearedTy, _hiddenTy, p);
        _scale = _lerp(_clearScale, _startScale, p);
        _rzDeg = -90.0;
        _clipTopPx = _pillCy;
      }

      _backdropAlpha = 1.0 - _easeOutCubic(elapsed / 200.0);
      _captionAlpha = 1.0 - _easeOutCubic(elapsed / 140.0);
      _cardOpacity = elapsed < (_closeTotalMs - 20) ? 1.0 : 0.0;

      setState(() {});

      if (elapsed >= _closeTotalMs) {
        _ticker.stop();
        if (mounted) {
          Navigator.of(context).pop();
        }
      }
    }
  }

  void _closeCard() {
    if (_isClosing) return;
    _isClosing = true;
    _canTilt = false;
    _tiltXDeg = 0;
    _tiltYDeg = 0;
    _hasStarted = false;
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _ticker.start();
  }

  String get _effectiveAddress {
    final addr = widget.walletAddress.trim();
    if (addr.isNotEmpty) return addr;
    return 'UQBFUCSBDK710QYVnBocfezDNvO7xxmLrJdAnLE8wciMF3Kc_VOID';
  }

  void _showToastMessage(String message) {
    _toastTimer?.cancel();
    setState(() {
      _toastText = message;
      _showToast = true;
    });
    _toastTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _showToast = false);
    });
  }

  void _copyTonAddress() {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: _effectiveAddress));
    _showToastMessage('Адрес кошелька скопирован');
  }

  Future<void> _openTopUpSite() async {
    HapticFeedback.lightImpact();
    final uri = Uri.parse('https://portalmsg.ru');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _openSendFlow() {
    HapticFeedback.lightImpact();
    _addressController.clear();
    _amountController.clear();
    if (!widget.isOwnProfile) {
      setState(() {
        _recipient = {
          'id': widget.holderUserId ?? 0,
          'first_name': widget.holderName,
          'last_name': '',
          'username': widget.holderUsername,
          'avatar': widget.holderAvatar,
          'verification': widget.holderVerification,
          'wallet_address': _effectiveAddress,
        };
        _mode = _OverlayMode.enterAmount;
        _lookupError = null;
        _sendError = null;
        _isLookingUp = false;
        _isSending = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _amountFocusNode.requestFocus();
      });
      return;
    }

    setState(() {
      _mode = _OverlayMode.enterAddress;
      _lookupError = null;
      _sendError = null;
      _recipient = null;
      _isLookingUp = false;
      _isSending = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _addressFocusNode.requestFocus();
    });
  }

  Future<void> _pasteAddress() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (data?.text ?? '').trim();
    if (text.isEmpty) return;
    _addressController.text = text;
    _addressController.selection = TextSelection.collapsed(offset: text.length);
    await _lookupWallet();
  }

  Future<void> _lookupWallet() async {
    final addr = _addressController.text.trim();
    if (addr.isEmpty) {
      setState(() => _lookupError = 'Введите адрес кошелька');
      return;
    }

    setState(() {
      _isLookingUp = true;
      _lookupError = null;
      _sendError = null;
    });

    try {
      final res = await ApiService.instance.lookupSparksWallet(addr);
      if (!mounted) return;
      if (res['isSelf'] == true) {
        setState(() {
          _isLookingUp = false;
          _lookupError = 'Нельзя отправить SPARKS самому себе';
        });
        return;
      }
      final userMap = res['user'];
      if (userMap is Map) {
        setState(() {
          _isLookingUp = false;
          _recipient = Map<String, dynamic>.from(userMap);
          _mode = _OverlayMode.enterAmount;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _amountFocusNode.requestFocus();
        });
      } else {
        setState(() {
          _isLookingUp = false;
          _lookupError = 'Кошелёк не найден';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLookingUp = false;
        _lookupError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _submitTransfer() async {
    if (_recipient == null || _isSending) return;
    final auth = context.read<AuthProvider>();
    final balance = auth.currentUser?.sparks ?? 0;
    final amount = int.tryParse(_amountController.text.trim()) ?? 0;

    if (amount < 1) {
      setState(() => _sendError = 'Введите сумму (минимум 1 SPARKS)');
      return;
    }
    if (amount > balance) {
      setState(() => _sendError = 'Недостаточно SPARKS на балансе');
      return;
    }

    final walletAddress =
        (_recipient!['wallet_address'] ?? _addressController.text).toString().trim();

    FocusScope.of(context).unfocus();
    setState(() {
      _isSending = true;
      _sendError = null;
    });

    try {
      final res = await ApiService.instance.transferSparks(
        walletAddress: walletAddress,
        amount: amount,
      );
      if (!mounted) return;

      final updatedSparks = res['sparks'] is int
          ? res['sparks'] as int
          : int.tryParse(res['sparks']?.toString() ?? '') ?? (balance - amount);
      auth.setSparks(updatedSparks);

      final chatProvider = context.read<ChatProvider>();
      final serverChatId = res['chatId'] is int
          ? res['chatId'] as int
          : int.tryParse(res['chatId']?.toString() ?? '') ?? 0;
      final rMap = res['recipient'] is Map
          ? Map<String, dynamic>.from(res['recipient'] as Map)
          : _recipient!;
      final recipientId = rMap['id'] is int
          ? rMap['id'] as int
          : int.tryParse(rMap['id']?.toString() ?? '') ?? (widget.holderUserId ?? 0);
      final fName = (rMap['first_name'] ?? _recipient!['first_name'] ?? '').toString().trim();
      final lName = (rMap['last_name'] ?? _recipient!['last_name'] ?? '').toString().trim();
      final uname = (rMap['username'] ?? _recipient!['username'] ?? '').toString().trim();
      final title = '$fName $lName'.trim().isNotEmpty
          ? '$fName $lName'.trim()
          : (uname.isNotEmpty ? '@$uname' : widget.holderName);

      Chat? targetChat;
      for (final c in chatProvider.chats) {
        if (!c.isChannel && !c.isGroup &&
            ((serverChatId > 0 && c.id == serverChatId) ||
             (recipientId > 0 && (c.participantId ?? c.id) == recipientId))) {
          targetChat = c;
          break;
        }
      }
      targetChat ??= Chat(
        id: serverChatId > 0 ? serverChatId : recipientId,
        title: title,
        type: 'direct',
        avatar: (_recipient!['avatar'] ?? widget.holderAvatar).toString(),
        participantId: recipientId > 0 ? recipientId : null,
        username: uname.isNotEmpty ? uname : null,
        verification: (_recipient!['verification'] ?? widget.holderVerification).toString(),
      );

      HapticFeedback.mediumImpact();
      FocusScope.of(context).unfocus();
      Navigator.of(context).pop(targetChat);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _sendError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _updateTilt(Offset localPos) {
    if (!_canTilt || _isClosing) return;
    final nx = (localPos.dx / _cardW).clamp(0.0, 1.0);
    final ny = (localPos.dy / _cardH).clamp(0.0, 1.0);
    setState(() {
      _tiltYDeg = (nx - 0.5) * 9.0;
      _tiltXDeg = (0.5 - ny) * 8.0;
      _glareAlignment = Alignment(nx * 2.0 - 1.0, ny * 2.0 - 1.0);
    });
  }

  void _resetTilt() {
    if (!_canTilt || _isClosing) return;
    setState(() {
      _tiltXDeg = 0;
      _tiltYDeg = 0;
      _glareAlignment = const Alignment(-0.4, -0.6);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sheenController.dispose();
    _toastTimer?.cancel();
    _addressController.dispose();
    _amountController.dispose();
    _addressFocusNode.dispose();
    _amountFocusNode.dispose();
    super.dispose();
  }

  String _formatFiat(int sparks) {
    // 1 Sparks = $0.0060
    final usd = sparks * 0.0060;
    final fixed = usd.toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    return '\$$intPart.${parts[1]}';
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    _cardW = math.min(334.0, size.width - 44.0);

    final liveSparks = widget.isOwnProfile
        ? (context.watch<AuthProvider>().currentUser?.sparks ?? widget.sparks)
        : widget.sparks;
    final cleanHolder = widget.holderName.trim().isNotEmpty
        ? widget.holderName.trim()
        : 'USER';
    final formattedSparks = SparksBalancePill.formatSparks(liveSparks);
    final blurSigma = (_backdropAlpha.clamp(0.0, 1.0)) * 18.0;

    final cardTransform = Matrix4.identity()
      ..setEntry(3, 2, 0.001)
      ..translate(_tx, _ty, 0.0)
      ..rotateZ(_rzDeg * math.pi / 180.0)
      ..rotateX(_tiltXDeg * math.pi / 180.0)
      ..rotateY(_tiltYDeg * math.pi / 180.0)
      ..scale(_scale, _scale, 1.0);

    Widget slotContent;
    if (_mode == _OverlayMode.card) {
      slotContent = Container(
        key: const ValueKey('mode_card'),
        width: size.width,
        height: size.height,
        padding: EdgeInsets.only(top: size.height * 0.08),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Caption above card
            Opacity(
              opacity: _captionAlpha.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, (1.0 - _captionAlpha.clamp(0.0, 1.0)) * 8.0),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    'У $cleanHolder $formattedSparks SPARKS',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      letterSpacing: -0.05,
                      color: Color(0xC2EBF0F6),
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Metallic TON / SPARKS Card
            Opacity(
              opacity: _cardOpacity.clamp(0.0, 1.0),
              child: Transform(
                alignment: Alignment.center,
                transform: cardTransform,
                child: GestureDetector(
                  onTap: _copyTonAddress,
                  onPanUpdate: (d) => _updateTilt(d.localPosition),
                  onPanEnd: (_) => _resetTilt(),
                  onPanCancel: _resetTilt,
                  child: MouseRegion(
                    onHover: (e) => _updateTilt(e.localPosition),
                    onExit: (_) => _resetTilt(),
                    child: _buildCardBody(
                      cleanHolder: cleanHolder,
                      formattedSparks: formattedSparks,
                      liveSparks: liveSparks,
                    ),
                  ),
                ),
              ),
            ),

            if (widget.isOwnProfile) ...[
              const SizedBox(height: 18),
              Opacity(
                opacity: _captionAlpha.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, (1.0 - _captionAlpha.clamp(0.0, 1.0)) * 10.0),
                  child: SizedBox(
                    width: _cardW,
                    child: Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: ElevatedButton.icon(
                              onPressed: _openSendFlow,
                              icon: const Icon(Icons.north_east_rounded, size: 18),
                              label: const Text(
                                'Отправить',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.black,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: ElevatedButton.icon(
                              onPressed: _openTopUpSite,
                              icon: const Icon(Icons.add_rounded, size: 19),
                              label: const Text(
                                'Пополнить',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.black,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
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
            ] else ...[
              const SizedBox(height: 18),
              Opacity(
                opacity: _captionAlpha.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, (1.0 - _captionAlpha.clamp(0.0, 1.0)) * 10.0),
                  child: SizedBox(
                    width: _cardW,
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: _openSendFlow,
                      icon: const Icon(Icons.north_east_rounded, size: 18),
                      label: const Text(
                        'Отправить',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    } else if (_mode == _OverlayMode.enterAddress) {
      slotContent = _buildEnterAddressView(size);
    } else {
      slotContent = _buildEnterAmountView(size, liveSparks);
    }

    if (_clipTopPx != null && _mode == _OverlayMode.card) {
      slotContent = ClipRect(
        clipper: _TopSlotClipper(_clipTopPx!),
        child: slotContent,
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_mode == _OverlayMode.enterAmount) {
            setState(() {
              _mode = widget.isOwnProfile
                  ? _OverlayMode.enterAddress
                  : _OverlayMode.card;
              _sendError = null;
            });
          } else if (_mode == _OverlayMode.enterAddress) {
            FocusScope.of(context).unfocus();
            setState(() {
              _mode = _OverlayMode.card;
              _lookupError = null;
            });
          } else {
            _closeCard();
          }
        }
      },
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            // Frosted radial-gradient backdrop
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (_mode != _OverlayMode.card) {
                    FocusScope.of(context).unfocus();
                    setState(() {
                      _mode = _OverlayMode.card;
                      _lookupError = null;
                      _sendError = null;
                    });
                  } else {
                    _closeCard();
                  }
                },
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: blurSigma,
                    sigmaY: blurSigma,
                  ),
                  child: Opacity(
                    opacity: _backdropAlpha.clamp(0.0, 1.0),
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(0.0, -0.6),
                          radius: 1.25,
                          colors: [
                            Color(0x70384656),
                            Color(0xC710151C),
                            Color(0xE00B0F14),
                          ],
                          stops: [0.0, 0.58, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Slot-clipped card layer / inline send flow
            Positioned.fill(
              child: IgnorePointer(
                ignoring: _isClosing,
                child: _mode == _OverlayMode.card
                    ? slotContent
                    : AnimatedSwitcher(
                        duration: const Duration(milliseconds: 240),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: slotContent,
                      ),
              ),
            ),

            // Copy toast
            Positioned(
              left: 0,
              right: 0,
              bottom: 28 + MediaQuery.of(context).padding.bottom,
              child: IgnorePointer(
                child: Center(
                  child: AnimatedOpacity(
                    opacity: _showToast ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: AnimatedScale(
                      scale: _showToast ? 1.0 : 0.96,
                      duration: const Duration(milliseconds: 220),
                      curve: const Cubic(0.22, 1, 0.36, 1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xEB181D24),
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x47000000),
                              blurRadius: 28,
                              offset: Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Text(
                          _toastText,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                            letterSpacing: -0.1,
                            decoration: TextDecoration.none,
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
    );
  }

  Widget _buildEnterAddressView(Size size) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      key: const ValueKey('mode_address'),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: bottomInset * 0.6),
      child: Center(
        child: SizedBox(
          width: _cardW,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Transparent glassy address input card
              Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                decoration: BoxDecoration(
                  color: const Color(0x16FFFFFF),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: const Color(0x28FFFFFF),
                    width: 1.0,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () {
                            FocusScope.of(context).unfocus();
                            setState(() {
                              _mode = _OverlayMode.card;
                              _lookupError = null;
                            });
                          },
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: const BoxDecoration(
                              color: Color(0x1AFFFFFF),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: Colors.white,
                              size: 14,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Адрес получателя',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: _pasteAddress,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x22FFFFFF),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'Вставить',
                              style: TextStyle(
                                fontFamily: AppTheme.fontText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _addressController,
                      focusNode: _addressFocusNode,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13.5,
                        color: Colors.white,
                      ),
                      cursorColor: Colors.white,
                      decoration: InputDecoration(
                        hintText: 'UQBF..._WORD',
                        hintStyle: const TextStyle(
                          fontFamily: 'monospace',
                          color: Color(0x66FFFFFF),
                        ),
                        filled: true,
                        fillColor: const Color(0x18000000),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0x1EFFFFFF)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0x1EFFFFFF)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0x55FFFFFF)),
                        ),
                      ),
                      textInputAction: TextInputAction.search,
                      onChanged: (_) {
                        if (_lookupError != null) {
                          setState(() => _lookupError = null);
                        }
                      },
                      onSubmitted: (_) => _lookupWallet(),
                    ),
                    if (_lookupError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _lookupError!,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFFF6B6B),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: _isLookingUp ? null : _lookupWallet,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    disabledBackgroundColor: const Color(0x55FFFFFF),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: _isLookingUp
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Text(
                          'Далее',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEnterAmountView(Size size, int balance) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final user = _recipient ?? const <String, dynamic>{};
    final fName = (user['first_name'] ?? '').toString().trim();
    final lName = (user['last_name'] ?? '').toString().trim();
    final uname = (user['username'] ?? '').toString().trim();
    final fullName = '$fName $lName'.trim();
    final displayName = fullName.isNotEmpty
        ? fullName
        : (uname.isNotEmpty ? '@$uname' : 'Пользователь');
    final verif = (user['verification'] ?? 'none').toString();
    final enteredAmount = int.tryParse(_amountController.text.trim()) ?? 0;
    final canSend = enteredAmount >= 1 && enteredAmount <= balance && !_isSending;

    return AnimatedPadding(
      key: const ValueKey('mode_amount'),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: bottomInset * 0.6),
      child: Center(
        child: SizedBox(
          width: _cardW,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Transparent glassy amount card
              Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                decoration: BoxDecoration(
                  color: const Color(0x16FFFFFF),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: const Color(0x28FFFFFF),
                    width: 1.0,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () {
                            if (!widget.isOwnProfile) {
                              FocusScope.of(context).unfocus();
                              setState(() {
                                _mode = _OverlayMode.card;
                                _sendError = null;
                              });
                              return;
                            }
                            setState(() {
                              _mode = _OverlayMode.enterAddress;
                              _sendError = null;
                            });
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _addressFocusNode.requestFocus();
                            });
                          },
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: const BoxDecoration(
                              color: Color(0x1AFFFFFF),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: Colors.white,
                              size: 14,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        AvatarWidget(
                          avatarUrl: user['avatar']?.toString(),
                          title: displayName,
                          size: 32,
                          verification: verif,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  if (VerificationBadge.isVerified(verif)) ...[
                                    VerificationBadge(verification: verif, size: 14),
                                    const SizedBox(width: 4),
                                  ],
                                  Flexible(
                                    child: Text(
                                      displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (uname.isNotEmpty)
                                Text(
                                  '@$uname',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontText,
                                    fontSize: 12,
                                    color: Color(0x99FFFFFF),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        IntrinsicWidth(
                          child: TextField(
                            controller: _amountController,
                            focusNode: _amountFocusNode,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            textAlign: TextAlign.center,
                            cursorColor: Colors.white,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 38,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                            decoration: const InputDecoration(
                              hintText: '0',
                              hintStyle: TextStyle(color: Color(0x55FFFFFF)),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                            onChanged: (_) => setState(() => _sendError = null),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'SPARKS',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                            color: Color(0x8FFFFFFF),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Доступно: ${SparksBalancePill.formatSparks(balance)} SPARKS',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 12.5,
                        color: Color(0x88FFFFFF),
                      ),
                    ),
                    if (enteredAmount > balance) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Недостаточно SPARKS на балансе',
                        style: TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFFF6B6B),
                        ),
                      ),
                    ] else if (_sendError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _sendError!,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFFF6B6B),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: canSend ? _submitTransfer : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    disabledBackgroundColor: const Color(0x44FFFFFF),
                    disabledForegroundColor: const Color(0x88FFFFFF),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: _isSending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Text(
                          'Отправить',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCardBody({
    required String cleanHolder,
    required String formattedSparks,
    required int liveSparks,
  }) {
    final addrCols = _splitAddressColumns(_effectiveAddress);
    return Container(
      width: _cardW,
      height: _cardH,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment(-0.85, -0.95),
          end: Alignment(0.85, 0.95),
          colors: [
            Color(0xFF6B7076),
            Color(0xFF575B61),
            Color(0xFF474B51),
          ],
          stops: [0.0, 0.48, 1.0],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x6B000000),
            blurRadius: 52,
            offset: Offset(0, 24),
          ),
          BoxShadow(
            color: Color(0x3D000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
        border: Border.all(
          color: const Color(0x38FFFFFF),
          width: 0.8,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            // Top-left & bottom-right metallic radial highlights
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-0.56, -0.64),
                    radius: 1.15,
                    colors: [
                      Color(0x29FFFFFF),
                      Color(0x00FFFFFF),
                    ],
                    stops: [0.0, 0.56],
                  ),
                ),
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.72, 0.76),
                    radius: 0.95,
                    colors: [
                      Color(0x14FFFFFF),
                      Color(0x00000000),
                    ],
                    stops: [0.0, 0.60],
                  ),
                ),
              ),
            ),

            // Repeating watermark pattern
            Positioned.fill(
              child: Opacity(
                opacity: 0.15,
                child: CustomPaint(
                  painter: _CardWatermarkPainter(),
                ),
              ),
            ),

            // Interactive specular glare
            Positioned.fill(
              child: Opacity(
                opacity: 0.75,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: _glareAlignment,
                      radius: 0.95,
                      colors: const [
                        Color(0x33FFFFFF),
                        Color(0x0DFFFFFF),
                        Color(0x00FFFFFF),
                      ],
                      stops: const [0.0, 0.42, 0.72],
                    ),
                  ),
                ),
              ),
            ),

            // One-shot metallic sheen sweep
            AnimatedBuilder(
              animation: _sheenAnim,
              builder: (context, _) {
                if (!_sheenController.isAnimating && _sheenAnim.value == 0) {
                  return const SizedBox.shrink();
                }
                final t = _sheenAnim.value;
                final dx = -_cardW * 0.65 + t * (_cardW * 2.2);
                final opacity = t < 0.22
                    ? (t / 0.22) * 0.9
                    : ((1.0 - t) / 0.78) * 0.9;
                return Positioned(
                  top: -_cardH * 0.3,
                  left: dx,
                  width: _cardW * 0.48,
                  height: _cardH * 1.6,
                  child: Opacity(
                    opacity: opacity.clamp(0.0, 1.0),
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.skewX(-0.32),
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment(-1.0, -0.2),
                            end: Alignment(1.0, 0.2),
                            colors: [
                              Color(0x00FFFFFF),
                              Color(0x29FFFFFF),
                              Color(0x00FFFFFF),
                            ],
                            stops: [0.0, 0.5, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),

            // Card inner content
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Balance & fiat equivalent
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    formattedSparks,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 27,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      letterSpacing: -0.68,
                                      height: 1.0,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  const Text(
                                    'SPARKS',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 25,
                                      fontWeight: FontWeight.w500,
                                      color: Color(0x8FFFFFFF),
                                      letterSpacing: -0.25,
                                      height: 1.0,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Padding(
                                padding: const EdgeInsets.only(left: 1),
                                child: Text(
                                  _formatFiat(liveSparks),
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontText,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: Color(0x9EFFFFFF),
                                    letterSpacing: -0.14,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Silver QR chip
                        GestureDetector(
                          onTap: _copyTonAddress,
                          child: Container(
                            width: 48,
                            height: 39,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(11),
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(0xFFE7EAED),
                                  Color(0xFFCFD4D9),
                                  Color(0xFFB9BFC5),
                                ],
                                stops: [0.0, 0.52, 1.0],
                              ),
                              border: Border.all(
                                color: const Color(0xC7FFFFFF),
                                width: 0.6,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x38000000),
                                  blurRadius: 10,
                                  offset: Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Center(
                              child: CustomPaint(
                                size: const Size(20, 20),
                                painter: _QrChipIconPainter(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(),

                  // Card holder name (owner of this Sparks balance)
                  Text(
                    cleanHolder.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.78,
                      color: Color(0xE6FFFFFF),
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),

            // Vertical TON address columns on right edge
            Positioned(
              top: 14,
              right: 10,
              bottom: 14,
              child: IgnorePointer(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _verticalAddressColumn(addrCols[1]),
                    const SizedBox(width: 3),
                    _verticalAddressColumn(addrCols[0]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _splitAddressColumns(String address) {
    final clean = address.trim();
    if (clean.isEmpty) return const ['', ''];
    final mid = (clean.length / 2).ceil();
    final col1 = _groupChunks(clean.substring(0, mid));
    final col2 = _groupChunks(clean.substring(mid));
    return [col1, col2];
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

  Widget _verticalAddressColumn(String text) {
    return RotatedBox(
      quarterTurns: 1,
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 7.4,
          fontWeight: FontWeight.w600,
          height: 1.0,
          letterSpacing: 0.45,
          color: Color(0x6B12161A),
          decoration: TextDecoration.none,
        ),
      ),
    );
  }
}

class _TopSlotClipper extends CustomClipper<Rect> {
  final double topY;
  _TopSlotClipper(this.topY);

  @override
  Rect getClip(Size size) {
    return Rect.fromLTRB(0, math.max(0, topY), size.width, size.height);
  }

  @override
  bool shouldReclip(covariant _TopSlotClipper oldClipper) {
    return oldClipper.topY != topY;
  }
}

class _QrChipIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final strokePaint = Paint()
      ..color = const Color(0xFF5D636A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9;

    final fillPaint = Paint()
      ..color = const Color(0xFF5D636A)
      ..style = PaintingStyle.fill;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2.2, 2.2, 6.2, 6.2),
        const Radius.circular(1.6),
      ),
      strokePaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(11.6, 2.2, 6.2, 6.2),
        const Radius.circular(1.6),
      ),
      strokePaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2.2, 11.6, 6.2, 6.2),
        const Radius.circular(1.6),
      ),
      strokePaint,
    );

    canvas.drawCircle(const Offset(12.6, 12.6), 1.25, fillPaint);
    canvas.drawCircle(const Offset(16.8, 12.6), 1.25, fillPaint);
    canvas.drawCircle(const Offset(14.7, 14.7), 1.25, fillPaint);
    canvas.drawCircle(const Offset(12.6, 16.8), 1.25, fillPaint);
    canvas.drawCircle(const Offset(16.8, 16.8), 1.25, fillPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CardWatermarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1D2024)
      ..style = PaintingStyle.fill;

    const tileW = 92.0;
    const tileH = 68.0;

    for (double y = -20; y < size.height + tileH; y += tileH) {
      for (double x = -20; x < size.width + tileW; x += tileW) {
        _drawWingedEmblem(canvas, Offset(x + 23, y + 22), paint);
        _drawWingedEmblem(canvas, Offset(x + 69, y + 56), paint);
      }
    }
  }

  void _drawWingedEmblem(Canvas canvas, Offset center, Paint paint) {
    final cx = center.dx;
    final cy = center.dy;
    final outer = Path()
      ..moveTo(cx, cy - 7.1)
      ..cubicTo(cx + 2.2, cy - 7.1, cx + 4.2, cy - 6.0, cx + 5.4, cy - 4.4)
      ..lineTo(cx + 9.0, cy - 6.3)
      ..lineTo(cx + 6.8, cy - 1.7)
      ..cubicTo(cx + 7.2, cy - 0.6, cx + 7.2, cy + 0.6, cx + 6.8, cy + 1.7)
      ..lineTo(cx + 9.0, cy + 6.3)
      ..lineTo(cx + 5.4, cy + 4.4)
      ..cubicTo(cx + 4.2, cy + 6.0, cx + 2.2, cy + 7.1, cx, cy + 7.1)
      ..cubicTo(cx - 2.2, cy + 7.1, cx - 4.2, cy + 6.0, cx - 5.4, cy + 4.4)
      ..lineTo(cx - 9.0, cy + 6.3)
      ..lineTo(cx - 6.8, cy + 1.7)
      ..cubicTo(cx - 7.2, cy + 0.6, cx - 7.2, cy - 0.6, cx - 6.8, cy - 1.7)
      ..lineTo(cx - 9.0, cy - 6.3)
      ..lineTo(cx - 5.4, cy - 4.4)
      ..cubicTo(cx - 4.2, cy - 6.0, cx - 2.2, cy - 7.1, cx, cy - 7.1)
      ..close();

    final hole = Path()
      ..addOval(Rect.fromCircle(center: center, radius: 2.9));

    final combined = Path.combine(PathOperation.difference, outer, hole);
    canvas.drawPath(combined, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
