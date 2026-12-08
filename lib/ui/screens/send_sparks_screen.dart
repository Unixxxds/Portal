import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_service.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';
import '../widgets/sparks_balance_card.dart';

class SendSparksScreen extends StatefulWidget {
  const SendSparksScreen({super.key});

  @override
  State<SendSparksScreen> createState() => _SendSparksScreenState();
}

class _SendSparksScreenState extends State<SendSparksScreen> {
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final FocusNode _amountFocusNode = FocusNode();

  bool _isLookingUp = false;
  bool _isSending = false;
  String? _lookupError;
  String? _sendError;
  Map<String, dynamic>? _recipient;

  @override
  void dispose() {
    _addressController.dispose();
    _amountController.dispose();
    _amountFocusNode.dispose();
    super.dispose();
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
      setState(() {
        _lookupError = 'Введите адрес кошелька';
        _recipient = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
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
          _recipient = null;
          _lookupError = 'Нельзя отправить SPARKS самому себе';
        });
        return;
      }
      final userMap = res['user'];
      if (userMap is Map) {
        setState(() {
          _isLookingUp = false;
          _recipient = Map<String, dynamic>.from(userMap);
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _amountFocusNode.requestFocus();
        });
      } else {
        setState(() {
          _isLookingUp = false;
          _recipient = null;
          _lookupError = 'Кошелёк не найден';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLookingUp = false;
        _recipient = null;
        _lookupError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  int get _enteredAmount => int.tryParse(_amountController.text.trim()) ?? 0;

  Future<void> _sendSparks() async {
    if (_recipient == null || _isSending) return;
    final auth = context.read<AuthProvider>();
    final balance = auth.currentUser?.sparks ?? 0;
    final amount = _enteredAmount;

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

      final fName = (_recipient!['first_name'] ?? '').toString().trim();
      final lName = (_recipient!['last_name'] ?? '').toString().trim();
      final uname = (_recipient!['username'] ?? '').toString().trim();
      final rName = '$fName $lName'.trim().isNotEmpty
          ? '$fName $lName'.trim()
          : (uname.isNotEmpty ? '@$uname' : 'пользователю');

      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF1F2934),
          content: Text(
            'Отправлено ${SparksBalancePill.formatSparks(amount)} SPARKS ($rName)',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _sendError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final balance = auth.currentUser?.sparks ?? 0;
    final amount = _enteredAmount;
    final canSend = _recipient != null && amount >= 1 && amount <= balance && !_isSending;

    return Scaffold(
      backgroundColor: const Color(0xFF0C0C0E),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0C0C0E),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Отправить SPARKS',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        actions: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF1F2934),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0x14FFFFFF)),
              ),
              child: Text(
                '${SparksBalancePill.formatSparks(balance)} SPARKS',
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFF4F7FA),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  // Step 1: Wallet address input card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF17171B),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0x14FFFFFF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'АДРЕС КОШЕЛЬКА ПОЛУЧАТЕЛЯ',
                          style: TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.6,
                            color: Color(0xFF8E929B),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _addressController,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13.5,
                            color: Colors.white,
                          ),
                          decoration: InputDecoration(
                            hintText: 'UQBF..._WORD',
                            hintStyle: const TextStyle(
                              fontFamily: 'monospace',
                              color: Color(0xFF565A64),
                            ),
                            filled: true,
                            fillColor: const Color(0xFF101014),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: Color(0x14FFFFFF)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: Color(0x14FFFFFF)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: Color(0x55FFFFFF)),
                            ),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_addressController.text.isNotEmpty)
                                  IconButton(
                                    icon: const Icon(Icons.close_rounded, color: Color(0xFF8E929B), size: 18),
                                    onPressed: () {
                                      _addressController.clear();
                                      setState(() {
                                        _recipient = null;
                                        _lookupError = null;
                                        _sendError = null;
                                      });
                                    },
                                  ),
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: TextButton(
                                    onPressed: _pasteAddress,
                                    style: TextButton.styleFrom(
                                      backgroundColor: const Color(0x1AFFFFFF),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      minimumSize: Size.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                                    child: const Text(
                                      'Вставить',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          textInputAction: TextInputAction.search,
                          onChanged: (_) {
                            setState(() {
                              _lookupError = null;
                              _recipient = null;
                            });
                          },
                          onSubmitted: (_) => _lookupWallet(),
                        ),
                        if (_lookupError != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _lookupError!,
                            style: const TextStyle(
                              color: Color(0xFFFF5E5E),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton(
                            onPressed: _isLookingUp ? null : _lookupWallet,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF26272E),
                              foregroundColor: Colors.white,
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
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    'Найти кошелёк',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Step 2: Recipient preview + Amount input
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    child: _recipient == null
                        ? const SizedBox.shrink()
                        : Column(
                            key: ValueKey(_recipient!['id']),
                            children: [
                              const SizedBox(height: 14),
                              _buildRecipientCard(_recipient!),
                              const SizedBox(height: 14),
                              _buildAmountCard(balance, amount),
                            ],
                          ),
                  ),
                ],
              ),
            ),

            if (_recipient != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: canSend ? _sendSparks : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      disabledBackgroundColor: const Color(0x33FFFFFF),
                      disabledForegroundColor: const Color(0x88FFFFFF),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: _isSending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.black,
                            ),
                          )
                        : Text(
                            amount >= 1
                                ? 'Отправить ${SparksBalancePill.formatSparks(amount)} SPARKS'
                                : 'Введите сумму',
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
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

  Widget _buildRecipientCard(Map<String, dynamic> user) {
    final fName = (user['first_name'] ?? '').toString().trim();
    final lName = (user['last_name'] ?? '').toString().trim();
    final uname = (user['username'] ?? '').toString().trim();
    final fullName = '$fName $lName'.trim();
    final displayName = fullName.isNotEmpty
        ? fullName
        : (uname.isNotEmpty ? '@$uname' : 'Пользователь');
    final verif = (user['verification'] ?? 'none').toString();
    final addr = (user['wallet_address'] ?? '').toString();
    final shortAddr = addr.length > 22
        ? '${addr.substring(0, 10)}...${addr.substring(addr.length - 10)}'
        : addr;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF17171B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x3334E89E)),
      ),
      child: Row(
        children: [
          AvatarWidget(
            avatarUrl: user['avatar']?.toString(),
            title: displayName,
            size: 46,
            userId: user['id'] is int ? user['id'] as int : int.tryParse('${user['id']}'),
            verification: verif,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (VerificationBadge.isVerified(verif)) ...[
                      VerificationBadge(verification: verif, size: 16),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  uname.isNotEmpty ? '@$uname • $shortAddr' : shortAddr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 12.5,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0x2234E89E),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              'Найден',
              style: TextStyle(
                color: Color(0xFF34E89E),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAmountCard(int balance, int amount) {
    final presets = <int>[50, 100, 250, 500];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF17171B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x14FFFFFF)),
      ),
      child: Column(
        children: [
          const Text(
            'СУММА ПЕРЕВОДА',
            style: TextStyle(
              fontFamily: AppTheme.fontText,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
              color: Color(0xFF8E929B),
            ),
          ),
          const SizedBox(height: 12),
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
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 38,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                  decoration: const InputDecoration(
                    hintText: '0',
                    hintStyle: TextStyle(color: Color(0xFF444852)),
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
                  fontWeight: FontWeight.w600,
                  color: Color(0x8FFFFFFF),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final p in presets)
                _amountChip('$p', () {
                  _amountController.text = '$p';
                  setState(() => _sendError = null);
                }),
              if (balance > 0)
                _amountChip('Всё', () {
                  _amountController.text = '$balance';
                  setState(() => _sendError = null);
                }),
            ],
          ),
          if (amount > balance) ...[
            const SizedBox(height: 12),
            const Text(
              'Недостаточно SPARKS на балансе',
              style: TextStyle(
                color: Color(0xFFFF5E5E),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ] else if (_sendError != null) ...[
            const SizedBox(height: 12),
            Text(
              _sendError!,
              style: const TextStyle(
                color: Color(0xFFFF5E5E),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _amountChip(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFF23242B),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x14FFFFFF)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

