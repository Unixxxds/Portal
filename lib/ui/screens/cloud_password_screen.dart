import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_service.dart';
import '../theme.dart';

enum _CloudPasswordStep {
  manage,
  verifyOldForChange,
  verifyOldForDisable,
  setupNew,
  success,
}

class CloudPasswordScreen extends StatefulWidget {
  const CloudPasswordScreen({super.key});

  @override
  State<CloudPasswordScreen> createState() => _CloudPasswordScreenState();
}

class _CloudPasswordScreenState extends State<CloudPasswordScreen> {
  final TextEditingController _oldPasswordController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  late _CloudPasswordStep _step;
  String? _verifiedOldPassword;
  bool _obscureOld = true;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final hasPassword =
        context.read<AuthProvider>().currentUser?.hasCloudPassword ?? false;
    _step = hasPassword
        ? _CloudPasswordStep.manage
        : _CloudPasswordStep.setupNew;
  }

  @override
  void dispose() {
    _oldPasswordController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _goBack() {
    if (_step == _CloudPasswordStep.verifyOldForChange ||
        _step == _CloudPasswordStep.verifyOldForDisable) {
      setState(() {
        _oldPasswordController.clear();
        _errorText = null;
        _step = _CloudPasswordStep.manage;
      });
      return;
    }
    if (_step == _CloudPasswordStep.setupNew && _verifiedOldPassword != null) {
      setState(() {
        _passwordController.clear();
        _confirmController.clear();
        _verifiedOldPassword = null;
        _errorText = null;
        _step = _CloudPasswordStep.manage;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _verifyOldForChange() async {
    final oldPwd = _oldPasswordController.text;
    if (oldPwd.isEmpty) {
      setState(() => _errorText = 'Введите текущий пароль');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _errorText = null;
      _isLoading = true;
    });

    final res = await ApiService.instance.verifyCurrentCloudPassword(oldPwd);
    if (!mounted) return;

    if (res['success'] == true) {
      HapticFeedback.lightImpact();
      setState(() {
        _verifiedOldPassword = oldPwd;
        _oldPasswordController.clear();
        _passwordController.clear();
        _confirmController.clear();
        _isLoading = false;
        _step = _CloudPasswordStep.setupNew;
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorText =
            (res['error'] ?? 'Неверный текущий облачный пароль').toString();
      });
    }
  }

  Future<void> _disableCloudPassword() async {
    final oldPwd = _oldPasswordController.text;
    if (oldPwd.isEmpty) {
      setState(() => _errorText = 'Введите текущий пароль');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _errorText = null;
      _isLoading = true;
    });

    final res = await ApiService.instance.removeCloudPassword(oldPwd);
    if (!mounted) return;

    if (res['success'] == true) {
      context.read<AuthProvider>().setHasCloudPassword(false);
      HapticFeedback.mediumImpact();
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        const SnackBar(content: Text('Облачный пароль отключён')),
      );
    } else {
      setState(() {
        _isLoading = false;
        _errorText = (res['error'] ?? 'Неверный облачный пароль').toString();
      });
    }
  }

  Future<void> _submitPassword() async {
    final p1 = _passwordController.text;
    final p2 = _confirmController.text;

    if (p1.isEmpty || p2.isEmpty) {
      setState(() => _errorText = 'Заполните оба поля');
      return;
    }
    if (p1.length < 4) {
      setState(() => _errorText = 'Пароль должен содержать минимум 4 символа');
      return;
    }
    if (p1 != p2) {
      setState(() => _errorText = 'Пароли не совпадают');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _errorText = null;
      _isLoading = true;
    });

    final res = _verifiedOldPassword != null
        ? await ApiService.instance.changeCloudPassword(
            currentPassword: _verifiedOldPassword!,
            newPassword: p1,
          )
        : await ApiService.instance.setCloudPassword(p1);
    if (!mounted) return;

    if (res['success'] == true) {
      context.read<AuthProvider>().setHasCloudPassword(true);
      HapticFeedback.mediumImpact();
      setState(() {
        _isLoading = false;
        _step = _CloudPasswordStep.success;
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorText =
            (res['error'] ?? 'Не удалось установить облачный пароль').toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: switch (_step) {
          _CloudPasswordStep.manage => _buildManageView(),
          _CloudPasswordStep.verifyOldForChange => _buildVerifyOldView(
              title: 'Текущий пароль',
              subtitle: 'Введите старый облачный пароль, чтобы задать новый.',
              buttonText: 'Продолжить',
              buttonColor: const Color(0xFF4C9EEB),
              onSubmit: _verifyOldForChange,
            ),
          _CloudPasswordStep.verifyOldForDisable => _buildVerifyOldView(
              title: 'Отключить пароль',
              subtitle: 'Введите облачный пароль, чтобы сбросить защиту аккаунта.',
              buttonText: 'Отключить',
              buttonColor: const Color(0xFFFF3B30),
              onSubmit: _disableCloudPassword,
            ),
          _CloudPasswordStep.setupNew => _buildSetupView(),
          _CloudPasswordStep.success => _buildSuccessView(),
        },
      ),
    );
  }

  Widget _buildBackHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GestureDetector(
          onTap: _goBack,
          child: Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: Color(0xFF1C1C1E),
              shape: BoxShape.circle,
            ),
            child: const Center(
              child: Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 16,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildManageView() {
    return Column(
      children: [
        _buildBackHeader(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                const SizedBox(height: 28),
                Lottie.asset(
                  'lib/assets/monkey.json',
                  width: 112,
                  height: 112,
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
                  'Ваш аккаунт защищён облачным паролем.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 14.5,
                    height: 1.38,
                    color: Color(0xFF8E8E93),
                  ),
                ),
                const SizedBox(height: 28),
                Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Column(
                    children: [
                      InkWell(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          setState(() {
                            _oldPasswordController.clear();
                            _errorText = null;
                            _step = _CloudPasswordStep.verifyOldForChange;
                          });
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 16,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.lock_reset_rounded,
                                color: Color(0xFF4C9EEB),
                                size: 22,
                              ),
                              SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  'Изменить пароль',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontText,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 15,
                                color: Color(0xFF48484A),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(
                        color: Color(0x1AFFFFFF),
                        thickness: 0.5,
                        indent: 54,
                        height: 1,
                      ),
                      InkWell(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          setState(() {
                            _oldPasswordController.clear();
                            _errorText = null;
                            _step = _CloudPasswordStep.verifyOldForDisable;
                          });
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 16,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.lock_open_rounded,
                                color: Color(0xFFFF453A),
                                size: 22,
                              ),
                              SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  'Отключить облачный пароль',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontText,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500,
                                    color: Color(0xFFFF453A),
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 15,
                                color: Color(0xFF48484A),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVerifyOldView({
    required String title,
    required String subtitle,
    required String buttonText,
    required Color buttonColor,
    required Future<void> Function() onSubmit,
  }) {
    return Column(
      children: [
        _buildBackHeader(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 24),
                Lottie.asset(
                  'lib/assets/monkey.json',
                  width: 112,
                  height: 112,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 14.5,
                    height: 1.38,
                    color: Color(0xFF8E8E93),
                  ),
                ),
                const SizedBox(height: 28),
                _buildPillInput(
                  controller: _oldPasswordController,
                  hintText: 'Введите пароль',
                  obscureText: _obscureOld,
                  onToggleObscure: () =>
                      setState(() => _obscureOld = !_obscureOld),
                  onSubmitted: (_) => _isLoading ? null : onSubmit(),
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorText!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFFF453A),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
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
              onPressed: _isLoading ? null : onSubmit,
              style: ElevatedButton.styleFrom(
                backgroundColor: buttonColor,
                foregroundColor: Colors.white,
                disabledBackgroundColor: buttonColor.withOpacity(0.55),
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
                  : Text(
                      buttonText,
                      style: const TextStyle(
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

  Widget _buildSetupView() {
    return Column(
      children: [
        _buildBackHeader(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 24),
                Lottie.asset(
                  'lib/assets/monkey.json',
                  width: 112,
                  height: 112,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 18),
                const Text(
                  'Введите пароль',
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
                  'Обязательно запомните этот пароль и никому его не передавайте.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 14.5,
                    height: 1.38,
                    color: Color(0xFF8E8E93),
                  ),
                ),
                const SizedBox(height: 28),
                _buildPillInput(
                  controller: _passwordController,
                  hintText: 'Введите пароль',
                  obscureText: _obscurePassword,
                  onToggleObscure: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
                const SizedBox(height: 12),
                _buildPillInput(
                  controller: _confirmController,
                  hintText: 'Подтвердите пароль',
                  obscureText: _obscureConfirm,
                  onToggleObscure: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
                  onSubmitted: (_) => _isLoading ? null : _submitPassword(),
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorText!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFFF453A),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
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
              onPressed: _isLoading ? null : _submitPassword,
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
                      'Установить',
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

  Widget _buildPillInput({
    required TextEditingController controller,
    required String hintText,
    required bool obscureText,
    required VoidCallback onToggleObscure,
    ValueChanged<String>? onSubmitted,
  }) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(999),
      ),
      alignment: Alignment.center,
      child: TextField(
        controller: controller,
        obscureText: obscureText,
        onSubmitted: onSubmitted,
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        style: const TextStyle(
          fontFamily: AppTheme.fontText,
          fontSize: 16,
          color: Colors.white,
        ),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: const TextStyle(
            fontFamily: AppTheme.fontText,
            fontSize: 16,
            color: Color(0xFF8E8E93),
          ),
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          suffixIcon: IconButton(
            onPressed: onToggleObscure,
            icon: Icon(
              obscureText
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              color: const Color(0xFF8E8E93),
              size: 20,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSuccessView() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const Spacer(flex: 3),
          Lottie.asset(
            'lib/assets/party.json',
            width: 112,
            height: 112,
            fit: BoxFit.contain,
          ),
          const SizedBox(height: 18),
          const Text(
            'Пароль установлен',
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
            'Этот пароль потребуется вводить при входе с нового устройства.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontText,
              fontSize: 14.5,
              height: 1.38,
              color: Color(0xFFAEAEB2),
            ),
          ),
          const Spacer(flex: 4),
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4C9EEB),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: const Text(
                  'К настройкам',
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
      ),
    );
  }
}
