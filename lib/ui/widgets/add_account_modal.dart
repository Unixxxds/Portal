import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';
import 'package:provider/provider.dart';
import '../../models/account_session.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_service.dart';
import '../../services/multi_account_service.dart';
import '../theme.dart';

enum AddAccountStep { email, code, cloudPassword }

enum _EmailProviderKind { none, yandex, gmail }

class AddAccountModal extends StatefulWidget {
  const AddAccountModal({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, __, ___) => const AddAccountModal(),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: FadeTransition(
              opacity: curved,
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  State<AddAccountModal> createState() => _AddAccountModalState();
}

class _AddAccountModalState extends State<AddAccountModal> {
  AddAccountStep _step = AddAccountStep.email;
  final _emailController = TextEditingController();
  final _emailFocusNode = FocusNode();
  final List<TextEditingController> _digitControllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _digitFocusNodes = List.generate(6, (_) => FocusNode());
  final _cloudPasswordController = TextEditingController();

  bool _isLoading = false;
  bool _obscureCloudPassword = true;
  int _greenSuccessCount = 0;
  String? _error;
  int _countdown = 0;
  Timer? _timer;

  String? _tempToken;
  String? _cloudPasswordHint;

  @override
  void initState() {
    super.initState();
    for (int i = 0; i < 6; i++) {
      final index = i;
      _digitFocusNodes[index].addListener(() {
        if (mounted) setState(() {});
      });
      _digitControllers[index].addListener(() {
        final text = _digitControllers[index].text;
        if (text.length > 1) {
          _handlePastedCode(text, index);
        } else if (text.length == 1 && index < 5) {
          _digitFocusNodes[index + 1].requestFocus();
        }
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailFocusNode.dispose();
    for (final c in _digitControllers) {
      c.dispose();
    }
    for (final f in _digitFocusNodes) {
      f.dispose();
    }
    _cloudPasswordController.dispose();
    _timer?.cancel();
    super.dispose();
  }

  _EmailProviderKind _detectProvider(String rawEmail) {
    final lower = rawEmail.trim().toLowerCase();
    final atIdx = lower.indexOf('@');
    if (atIdx == -1) return _EmailProviderKind.none;
    final domain = lower.substring(atIdx + 1);
    if (domain.startsWith('yandex.') || domain.startsWith('ya.')) {
      return _EmailProviderKind.yandex;
    }
    if (domain.startsWith('gmail.')) {
      return _EmailProviderKind.gmail;
    }
    return _EmailProviderKind.none;
  }

  void _handlePastedCode(String text, int fromIndex) {
    final digits = text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return;

    for (int i = 0; i < 6; i++) {
      if (i < digits.length) {
        _digitControllers[i].text = digits[i];
      }
    }
    final nextFocus = digits.length < 6 ? digits.length : 5;
    _digitFocusNodes[nextFocus].requestFocus();

    if (digits.length >= 6) {
      _verifyCode();
    }
  }

  void _startCountdown() {
    setState(() => _countdown = 45);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdown > 0) {
        setState(() => _countdown--);
      } else {
        timer.cancel();
      }
    });
  }

  String _getCode() {
    return _digitControllers.map((c) => c.text.trim()).join();
  }

  Future<void> _onEmailContinuePressed() async {
    final email = _emailController.text.trim().toLowerCase();
    final emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

    if (email.isEmpty || !emailRegex.hasMatch(email)) {
      setState(() => _error = 'Введите корректный адрес электронной почты');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    HapticFeedback.selectionClick();

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.65),
      builder: (dialogCtx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 28),
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  email,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Правильно ли указана почта?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 14.5,
                    color: Color(0xFFAEAEB2),
                  ),
                ),
                const SizedBox(height: 16),
                GestureDetector(
                  onTap: () => Navigator.of(dialogCtx).pop(false),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6, horizontal: 16),
                    child: Text(
                      'Изменить',
                      style: TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF4C9EEB),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(dialogCtx).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4C9EEB),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: const Text(
                      'Продолжить',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (confirmed == true && mounted) {
      await _sendCode();
    } else if (mounted) {
      _emailFocusNode.requestFocus();
    }
  }

  Future<void> _sendCode() async {
    final email = _emailController.text.trim().toLowerCase();
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final res = await ApiService.instance.sendCode(email);
      if (res['success'] == true) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _step = AddAccountStep.code;
        });
        for (final c in _digitControllers) {
          c.clear();
        }
        _startCountdown();
        Future.delayed(const Duration(milliseconds: 180), () {
          if (mounted) _digitFocusNodes[0].requestFocus();
        });
      } else {
        throw Exception(res['message'] ?? 'Не удалось отправить код');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _verifyCode() async {
    final code = _getCode();
    if (code.length < 6) {
      setState(() => _error = 'Введите полный 6-значный код');
      return;
    }

    final email = _emailController.text.trim().toLowerCase();
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final res = await ApiService.instance.verifyCode(email, code);
      if (res['success'] == true) {
        // Sequentially light up all 6 code boxes green before proceeding
        HapticFeedback.mediumImpact();
        for (int i = 1; i <= 6; i++) {
          if (!mounted) return;
          setState(() => _greenSuccessCount = i);
          await Future.delayed(const Duration(milliseconds: 75));
        }
        await Future.delayed(const Duration(milliseconds: 180));
        if (!mounted) return;

        if (res['requiresCloudPassword'] == true) {
          setState(() {
            _tempToken = res['tempToken']?.toString();
            _cloudPasswordHint = res['hint']?.toString();
            _step = AddAccountStep.cloudPassword;
            _isLoading = false;
            _greenSuccessCount = 0;
          });
          return;
        }

        if (res['token'] != null && res['user'] != null) {
          await _finishLogin(
            token: res['token'].toString(),
            userData: res['user'] as Map<String, dynamic>,
          );
        }
      } else {
        throw Exception(
          res['error'] ?? res['message'] ?? 'Неверный код подтверждения',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _verifyCloudPassword() async {
    if (_tempToken == null) return;
    final password = _cloudPasswordController.text.trim();
    if (password.isEmpty) {
      setState(() => _error = 'Введите облачный пароль');
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final res =
          await ApiService.instance.verifyCloudPassword(_tempToken!, password);
      if (res['success'] == true &&
          res['token'] != null &&
          res['user'] != null) {
        await _finishLogin(
          token: res['token'].toString(),
          userData: res['user'] as Map<String, dynamic>,
        );
      } else {
        throw Exception(res['error'] ?? 'Неверный облачный пароль');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _finishLogin({
    required String token,
    required Map<String, dynamic> userData,
  }) async {
    final newUser = User.fromJson(userData);
    final newSession = AccountSession(
      userId: newUser.id,
      token: token,
      user: newUser,
      lastActive: DateTime.now(),
    );

    await MultiAccountService.instance.saveAccount(newSession);

    if (!mounted) return;
    final authProvider = context.read<AuthProvider>();
    await authProvider.switchAccount(newSession, context);

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF34C759),
                size: 20,
              ),
              const SizedBox(width: 10),
              Text(
                'Вы вошли как ${newUser.fullName.isNotEmpty ? newUser.fullName : newUser.username}',
              ),
            ],
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF1C1C1E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      );
    }
  }

  void _handleTopLeftTap() {
    if (_step == AddAccountStep.email) {
      Navigator.of(context).pop();
    } else if (_step == AddAccountStep.code) {
      setState(() {
        _step = AddAccountStep.email;
        _error = null;
      });
    } else {
      setState(() {
        _step = AddAccountStep.code;
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Top-left circular Close (X) / Back (<) button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  onTap: _handleTopLeftTap,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: Color(0xFF1C1C1E),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Icon(
                        _step == AddAccountStep.email
                            ? Icons.close_rounded
                            : Icons.arrow_back_ios_new_rounded,
                        size: _step == AddAccountStep.email ? 20 : 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: switch (_step) {
                  AddAccountStep.email => _buildEmailStep(),
                  AddAccountStep.code => _buildCodeStep(),
                  AddAccountStep.cloudPassword => _buildCloudPasswordStep(),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmailStep() {
    final provider = _detectProvider(_emailController.text);

    return Column(
      key: const ValueKey('step_email'),
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Lottie.asset(
                        'lib/assets/email.json',
                        width: 96,
                        height: 96,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 18),
                const Text(
                  'Почта',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Введите свою электронную почту',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 15,
                    color: Color(0xFF8E8E93),
                  ),
                ),
                const SizedBox(height: 32),

                // Provider detection row + Email input (matching reference screenshot 1)
                Column(
                  children: [
                    Divider(
                      height: 1,
                      thickness: 0.6,
                      color: Colors.white.withOpacity(0.14),
                    ),
                    SizedBox(
                      height: 50,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              child: switch (provider) {
                                _EmailProviderKind.yandex => Row(
                                    key: const ValueKey('yandex'),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(5),
                                        child: Image.asset(
                                          'lib/assets/yandex.png',
                                          width: 22,
                                          height: 22,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      const Text(
                                        'Yandex',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontText,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF4C9EEB),
                                        ),
                                      ),
                                    ],
                                  ),
                                _EmailProviderKind.gmail => Row(
                                    key: const ValueKey('gmail'),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SvgPicture.asset(
                                        'lib/assets/gmail.svg',
                                        width: 22,
                                        height: 22,
                                      ),
                                      const SizedBox(width: 10),
                                      const Text(
                                        'Gmail',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontText,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF4C9EEB),
                                        ),
                                      ),
                                    ],
                                  ),
                                _EmailProviderKind.none => const Text(
                                    'Не выбрано',
                                    key: ValueKey('none'),
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontText,
                                      fontSize: 16.5,
                                      color: Color(0xFF8E8E93),
                                    ),
                                  ),
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.6,
                      color: Colors.white.withOpacity(0.14),
                    ),
                    SizedBox(
                      height: 52,
                      child: TextField(
                        controller: _emailController,
                        focusNode: _emailFocusNode,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => setState(() => _error = null),
                        onSubmitted: (_) =>
                            _isLoading ? null : _onEmailContinuePressed(),
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 17,
                          color: Colors.white,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'name@example.com',
                          hintStyle: TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 17,
                            color: Color(0xFF636366),
                          ),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 14,
                          ),
                        ),
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.6,
                      color: Colors.white.withOpacity(0.14),
                    ),
                  ],
                ),

                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 13.5,
                      color: Color(0xFFFF453A),
                    ),
                  ),
                ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _onEmailContinuePressed,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4C9EEB),
                foregroundColor: Colors.white,
                disabledBackgroundColor:
                    const Color(0xFF4C9EEB).withOpacity(0.55),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Продолжить',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCodeStep() {
    return Column(
      key: const ValueKey('step_code'),
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Lottie.asset(
                        'lib/assets/code.json',
                        width: 96,
                        height: 96,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 18),
                const Text(
                  'Введите код',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Код отправлен через Portal на другое устройство, проверьте его или введите код с почты',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 14.5,
                    height: 1.38,
                    color: Color(0xFFAEAEB2),
                  ),
                ),
                const SizedBox(height: 30),

                // 6 Digit input boxes matching Screenshot 3
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(6, (index) {
                    final isFocused = _digitFocusNodes[index].hasFocus;
                    final isGreen = index < _greenSuccessCount;
                    return Padding(
                      padding: EdgeInsets.only(right: index < 5 ? 8 : 0),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        width: 46,
                        height: 54,
                        decoration: BoxDecoration(
                          color: isGreen
                              ? const Color(0x2434C759)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isGreen
                                ? const Color(0xFF34C759)
                                : (isFocused
                                    ? const Color(0xFF4C9EEB)
                                    : Colors.white.withOpacity(0.22)),
                            width: (isGreen || isFocused) ? 1.8 : 1.1,
                          ),
                        ),
                        child: Center(
                          child: TextField(
                            controller: _digitControllers[index],
                            focusNode: _digitFocusNodes[index],
                            enabled: _greenSuccessCount == 0,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            maxLength: 6,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: (val) {
                              if (_error != null) {
                                setState(() => _error = null);
                              }
                              if (val.isEmpty && index > 0) {
                                _digitFocusNodes[index - 1].requestFocus();
                              } else if (val.length == 1 &&
                                  _getCode().length == 6) {
                                _verifyCode();
                              }
                            },
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: isGreen
                                  ? const Color(0xFF34C759)
                                  : Colors.white,
                            ),
                            decoration: const InputDecoration(
                              counterText: '',
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),

                if (_isLoading) ...[
                  const SizedBox(height: 22),
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Color(0xFF4C9EEB),
                    ),
                  ),
                ],

                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 13.5,
                      color: Color(0xFFFF453A),
                    ),
                  ),
                ],

                const SizedBox(height: 28),
                GestureDetector(
                  onTap: _countdown > 0 || _isLoading ? null : _sendCode,
                  child: Text(
                    _countdown > 0
                        ? 'Отправить код повторно ($_countdown с)'
                        : 'Отправить код повторно',
                    style: TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: _countdown > 0
                          ? const Color(0xFF8E8E93)
                          : const Color(0xFF4C9EEB),
                    ),
                  ),
                ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCloudPasswordStep() {
    return Column(
      key: const ValueKey('step_2fa'),
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 36),
                Lottie.asset(
                  'lib/assets/monkey.json',
                  width: 96,
                  height: 96,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 18),
                const Text(
                  'Облачный пароль',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Этот аккаунт защищён облачным паролем. Введите его для входа.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 14.5,
                    height: 1.38,
                    color: Color(0xFF8E8E93),
                  ),
                ),
                if (_cloudPasswordHint != null &&
                    _cloudPasswordHint!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Подсказка: $_cloudPasswordHint',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 13.5,
                      color: Color(0xFF4C9EEB),
                    ),
                  ),
                ],
                const SizedBox(height: 28),
                Container(
                  height: 52,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  alignment: Alignment.center,
                  child: TextField(
                    controller: _cloudPasswordController,
                    obscureText: _obscureCloudPassword,
                    onSubmitted: (_) =>
                        _isLoading ? null : _verifyCloudPassword(),
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 16,
                      color: Colors.white,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Введите пароль',
                      hintStyle: const TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 16,
                        color: Color(0xFF8E8E93),
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      suffixIcon: IconButton(
                        onPressed: () => setState(
                          () => _obscureCloudPassword = !_obscureCloudPassword,
                        ),
                        icon: Icon(
                          _obscureCloudPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          color: const Color(0xFF8E8E93),
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 13.5,
                      color: Color(0xFFFF453A),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _verifyCloudPassword,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4C9EEB),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Войти',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
