import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../theme.dart';
import '../../models/chat.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_service.dart';
import '../widgets/telegram_chat_route.dart';

class ChannelGiveawaysScreen extends StatefulWidget {
  final Chat channel;

  const ChannelGiveawaysScreen({super.key, required this.channel});

  @override
  State<ChannelGiveawaysScreen> createState() => _ChannelGiveawaysScreenState();
}

class _ChannelGiveawaysScreenState extends State<ChannelGiveawaysScreen> {
  List<Map<String, dynamic>> _giveaways = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadGiveaways();
  }

  Future<void> _loadGiveaways() async {
    setState(() => _isLoading = true);
    final list = await ApiService.instance.getChannelGiveaways(widget.channel.id);
    if (!mounted) return;
    setState(() {
      _giveaways = list;
      _isLoading = false;
    });
  }

  Future<void> _openCreateWizard() async {
    final created = await Navigator.of(context).push<bool>(
      TelegramChatRoute(
        builder: (_) => CreateGiveawayScreen(channel: widget.channel),
      ),
    );
    if (created == true && mounted) {
      _loadGiveaways();
    }
  }

  String _formatPrizeSummary(Map<String, dynamic> g) {
    final type = (g['prize_type'] ?? '').toString();
    final winners = g['winner_count'] ?? 1;
    if (type == 'premium') {
      final months = g['premium_months'] ?? 1;
      final label = months == 12 ? '1 год' : '$months мес.';
      return '$winners × Portal Premium ($label)';
    } else if (type == 'sparks') {
      final amount = g['sparks_amount'] ?? 0;
      return '$amount Sparks ($winners поб.)';
    } else if (type == 'gift') {
      final name = (g['gift_name'] ?? 'Подарок').toString();
      return '$winners × $name';
    }
    return 'Розыгрыш';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1C1C1E),
        elevation: 0,
        title: const Text(
          'Розыгрыши',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            fontFamily: AppTheme.fontDisplay,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _giveaways.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 120,
                          height: 120,
                          child: Lottie.asset('lib/assets/giveaway.json', repeat: true),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Запустите розыгрыш в канале',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            fontFamily: AppTheme.fontDisplay,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Разыграйте Portal Premium, Sparks или подарки среди подписчиков вашего или другого канала.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.65),
                            fontSize: 14.5,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: _openCreateWizard,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0A84FF),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              'Создать розыгрыш',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _giveaways.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, idx) {
                          final g = _giveaways[idx];
                          final isCompleted = g['status'] == 'completed';
                          final participants = g['participants_count'] ?? 0;
                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1C1C1E),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0x1AFFFFFF)),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Lottie.asset('lib/assets/giveaway.json', repeat: !isCompleted),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (g['title'] ?? '').toString().isNotEmpty
                                            ? g['title'].toString()
                                            : _formatPrizeSummary(g),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${_formatPrizeSummary(g)} • Участников: $participants',
                                        style: TextStyle(
                                          color: Colors.white.withOpacity(0.6),
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: isCompleted
                                        ? const Color(0xFF34C759).withOpacity(0.18)
                                        : const Color(0xFF0A84FF).withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    isCompleted ? 'Завершён' : 'Активен',
                                    style: TextStyle(
                                      color: isCompleted
                                          ? const Color(0xFF34C759)
                                          : const Color(0xFF0A84FF),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          onPressed: _openCreateWizard,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0A84FF),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            'Создать новый розыгрыш',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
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

class CreateGiveawayScreen extends StatefulWidget {
  final Chat channel;

  const CreateGiveawayScreen({super.key, required this.channel});

  @override
  State<CreateGiveawayScreen> createState() => _CreateGiveawayScreenState();
}

class _CreateGiveawayScreenState extends State<CreateGiveawayScreen> {
  // 'premium' | 'sparks' | 'gift'
  String _prizeType = 'premium';
  int _premiumMonths = 1; // 1, 3, 6, 12

  final TextEditingController _sparksController = TextEditingController(text: '100');
  final TextEditingController _winnersController = TextEditingController(text: '1');
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _conditionsController = TextEditingController();

  // Gift selection
  static final List<_GiftChoice> _giftChoices = [
    _GiftChoice(id: 'bear', name: 'Мишка', assetPath: 'lib/assets/gifts/standart/bear.json', price: 20, isImage: false),
    _GiftChoice(id: 'heart', name: 'Сердечко', assetPath: 'lib/assets/gifts/standart/heart.json', price: 20, isImage: false),
    _GiftChoice(id: 'cars', name: 'Lada Priora', assetPath: 'lib/assets/gifts/cars/lada-model-priora.png', price: 50, isImage: true),
    _GiftChoice(id: 'gargona', name: 'Chrome Gorgon', assetPath: 'lib/assets/gifts/gargona/Chrome-Gorgon.json', price: 50, isImage: false),
    _GiftChoice(id: 'girl', name: 'Anime Girl', assetPath: 'lib/assets/gifts/girl/animegirl.json', price: 50, isImage: false),
    _GiftChoice(id: 'theel', name: 'Bumblebee', assetPath: 'lib/assets/gifts/theel/Bumblebee.json', price: 50, isImage: false),
  ];
  _GiftChoice _selectedGift = _giftChoices.first;

  DateTime _endsAt = DateTime.now().add(const Duration(hours: 24));

  // Condition channel (defaults to current channel)
  late int _requiredChannelChatId;
  late String _requiredChannelTitle;
  bool _useOtherChannel = false;

  bool _isSubmitting = false;

  static const Map<int, int> _premiumRubles = {
    1: 150,
    3: 390,
    6: 690,
    12: 1190,
  };

  @override
  void initState() {
    super.initState();
    _requiredChannelChatId = widget.channel.id;
    _requiredChannelTitle = widget.channel.title;
  }

  @override
  void dispose() {
    _sparksController.dispose();
    _winnersController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _conditionsController.dispose();
    super.dispose();
  }

  int get _winnerCount => (int.tryParse(_winnersController.text.trim()) ?? 1).clamp(1, 10000);

  int get _sparksAmount => int.tryParse(_sparksController.text.trim()) ?? 0;

  int get _totalCostSparks {
    if (_prizeType == 'premium') {
      final rub = _premiumRubles[_premiumMonths] ?? 150;
      return rub * 2 * _winnerCount; // 1 Sparks = 0.5 RUB
    } else if (_prizeType == 'sparks') {
      return _sparksAmount > 0 ? _sparksAmount : 0;
    } else {
      return _selectedGift.price * _winnerCount;
    }
  }

  double get _totalCostRubles => _totalCostSparks * 0.5;

  Future<void> _pickEndDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _endsAt.isAfter(now) ? _endsAt : now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_endsAt),
    );
    if (time == null || !mounted) return;

    final combined = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (combined.isBefore(DateTime.now().add(const Duration(minutes: 1)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Выберите дату и время в будущем')),
      );
      return;
    }
    setState(() => _endsAt = combined);
  }

  Future<void> _pickChannel() async {
    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _ChannelPickerSheet(),
    );
    if (selected != null && mounted) {
      setState(() {
        _requiredChannelChatId = (selected['chat_id'] as num).toInt();
        _requiredChannelTitle = (selected['title'] ?? 'Канал').toString();
        _useOtherChannel = _requiredChannelChatId != widget.channel.id;
      });
    }
  }

  Future<void> _submit() async {
    final winners = int.tryParse(_winnersController.text.trim()) ?? 0;
    if (winners < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Укажите количество победителей (минимум 1)')),
      );
      return;
    }
    if (_prizeType == 'sparks' && _sparksAmount < winners) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Сумма Sparks должна быть не меньше количества победителей ($winners)')),
      );
      return;
    }
    if (_endsAt.isBefore(DateTime.now().add(const Duration(minutes: 1)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Дата окончания должна быть в будущем')),
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final balance = auth.currentUser?.sparks ?? 0;
    final cost = _totalCostSparks;
    if (balance < cost) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Недостаточно Sparks: нужно $cost, на балансе $balance')),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await ApiService.instance.createChannelGiveaway(
        channelChatId: widget.channel.id,
        prizeType: _prizeType,
        premiumMonths: _prizeType == 'premium' ? _premiumMonths : 0,
        sparksAmount: _prizeType == 'sparks' ? _sparksAmount : 0,
        giftId: _prizeType == 'gift' ? _selectedGift.id : '',
        winnerCount: winners,
        requiredChannelChatId: _requiredChannelChatId,
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim(),
        conditionsText: _conditionsController.text.trim(),
        endsAt: _endsAt,
      );

      auth.deductSparks(cost);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  String _formatDate(DateTime dt) {
    final months = [
      'янв', 'фев', 'мар', 'апр', 'май', 'июн',
      'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'
    ];
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} в $h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final balance = auth.currentUser?.sparks ?? 0;
    final cost = _totalCostSparks;
    final canPay = balance >= cost && cost > 0 && !_isSubmitting;

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1C1C1E),
        elevation: 0,
        title: const Text(
          'Новый розыгрыш',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            fontFamily: AppTheme.fontDisplay,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
        children: [
          _sectionTitle('ЧТО РАЗЫГРЫВАЕМ'),
          const SizedBox(height: 8),
          Row(
            children: [
              _prizeTypeChip('premium', 'Portal Premium', Icons.star_rounded),
              const SizedBox(width: 8),
              _prizeTypeChip('sparks', 'Sparks', Icons.bolt_rounded),
              const SizedBox(width: 8),
              _prizeTypeChip('gift', 'Подарки', Icons.card_giftcard_rounded),
            ],
          ),
          const SizedBox(height: 20),

          if (_prizeType == 'premium') ...[
            _sectionTitle('СРОК ПОДПИСКИ'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _durationChip(1, '1 месяц', '150 ₽ (300 Sparks)'),
                _durationChip(3, '3 месяца', '390 ₽ (780 Sparks)'),
                _durationChip(6, '6 месяцев', '690 ₽ (1380 Sparks)'),
                _durationChip(12, '1 год', '1190 ₽ (2380 Sparks)'),
              ],
            ),
            const SizedBox(height: 20),
          ] else if (_prizeType == 'sparks') ...[
            _sectionTitle('КОЛИЧЕСТВО SPARKS'),
            const SizedBox(height: 8),
            _textField(
              controller: _sparksController,
              hint: 'Например, 500',
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 20),
          ] else ...[
            _sectionTitle('ВЫБЕРИТЕ ПОДАРОК'),
            const SizedBox(height: 8),
            SizedBox(
              height: 122,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _giftChoices.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, idx) {
                  final g = _giftChoices[idx];
                  final selected = _selectedGift.id == g.id;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedGift = g),
                    child: Container(
                      width: 104,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: selected ? const Color(0xFF0A84FF).withOpacity(0.2) : const Color(0xFF1C1C1E),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: selected ? const Color(0xFF0A84FF) : const Color(0x1AFFFFFF),
                          width: selected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            height: 52,
                            child: g.isImage
                                ? Image.asset(g.assetPath, fit: BoxFit.contain)
                                : Lottie.asset(g.assetPath, repeat: true),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            g.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${g.price} Sparks',
                            style: TextStyle(color: Colors.white.withOpacity(0.65), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
          ],

          _sectionTitle('КОЛИЧЕСТВО ПОБЕДИТЕЛЕЙ'),
          const SizedBox(height: 8),
          _textField(
            controller: _winnersController,
            hint: '1',
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 20),

          _sectionTitle('ДАТА ОКОНЧАНИЯ РОЗЫГРЫША'),
          const SizedBox(height: 8),
          InkWell(
            onTap: _pickEndDateTime,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0x1AFFFFFF)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.calendar_today_rounded, color: const Color(0xFF0A84FF), size: 20),
                  const SizedBox(width: 12),
                  Text(
                    _formatDate(_endsAt),
                    style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w500),
                  ),
                  const Spacer(),
                  Text('Изменить', style: TextStyle(color: const Color(0xFF0A84FF), fontSize: 14)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          _sectionTitle('УСЛОВИЕ ПОДПИСКИ'),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x1AFFFFFF)),
            ),
            child: Column(
              children: [
                RadioListTile<bool>(
                  value: false,
                  groupValue: _useOtherChannel,
                  activeColor: const Color(0xFF0A84FF),
                  title: Text(
                    'Подписка на этот канал (${widget.channel.title})',
                    style: const TextStyle(color: Colors.white, fontSize: 14.5),
                  ),
                  onChanged: (v) {
                    if (v == false) {
                      setState(() {
                        _useOtherChannel = false;
                        _requiredChannelChatId = widget.channel.id;
                        _requiredChannelTitle = widget.channel.title;
                      });
                    }
                  },
                ),
                const Divider(height: 1, color: Color(0x1AFFFFFF)),
                ListTile(
                  onTap: _pickChannel,
                  leading: Radio<bool>(
                    value: true,
                    groupValue: _useOtherChannel,
                    activeColor: const Color(0xFF0A84FF),
                    onChanged: (_) => _pickChannel(),
                  ),
                  title: Text(
                    _useOtherChannel
                        ? 'Другой канал: $_requiredChannelTitle'
                        : 'Подписка на другой канал',
                    style: const TextStyle(color: Colors.white, fontSize: 14.5),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          _sectionTitle('ИНФОРМАЦИЯ'),
          const SizedBox(height: 8),
          _textField(controller: _titleController, hint: 'Название розыгрыша'),
          const SizedBox(height: 10),
          _textField(controller: _descriptionController, hint: 'Описание (опционально)', maxLines: 2),
          const SizedBox(height: 10),
          _textField(controller: _conditionsController, hint: 'Дополнительные условия (опционально)', maxLines: 2),
          const SizedBox(height: 22),

          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x1AFFFFFF)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Стоимость призов:', style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 14)),
                    Text(
                      '$cost Sparks (${_totalCostRubles.toStringAsFixed(0)} ₽)',
                      style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Ваш баланс Sparks:', style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 14)),
                    Text(
                      '$balance Sparks',
                      style: TextStyle(
                        color: balance >= cost ? const Color(0xFF34C759) : const Color(0xFFFF453A),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: canPay ? _submit : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0A84FF),
                disabledBackgroundColor: Colors.white.withOpacity(0.12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                    )
                  : Text(
                      balance >= cost
                          ? 'Оплатить $cost Sparks и запустить'
                          : 'Недостаточно Sparks ($balance / $cost)',
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: TextStyle(
        color: Colors.white.withOpacity(0.55),
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
      ),
    );
  }

  Widget _prizeTypeChip(String id, String label, IconData icon) {
    final selected = _prizeType == id;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _prizeType = id),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF0A84FF).withOpacity(0.22) : const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? const Color(0xFF0A84FF) : const Color(0x1AFFFFFF),
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: selected ? const Color(0xFF0A84FF) : Colors.white70, size: 22),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _durationChip(int months, String title, String sub) {
    final selected = _premiumMonths == months;
    return GestureDetector(
      onTap: () => setState(() => _premiumMonths = months),
      child: Container(
        width: (MediaQuery.of(context).size.width - 40) / 2,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF0A84FF).withOpacity(0.22) : const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF0A84FF) : const Color(0x1AFFFFFF),
            width: selected ? 1.6 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(color: Colors.white.withOpacity(0.65), fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String hint,
    int maxLines = 1,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      style: const TextStyle(color: Colors.white, fontSize: 15),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: Colors.white.withOpacity(0.4)),
        filled: true,
        fillColor: const Color(0xFF1C1C1E),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0x1AFFFFFF)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0x1AFFFFFF)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: const Color(0xFF0A84FF), width: 1.5),
        ),
      ),
    );
  }
}

class _GiftChoice {
  final String id;
  final String name;
  final String assetPath;
  final int price;
  final bool isImage;

  const _GiftChoice({
    required this.id,
    required this.name,
    required this.assetPath,
    required this.price,
    required this.isImage,
  });
}

class _ChannelPickerSheet extends StatefulWidget {
  const _ChannelPickerSheet();

  @override
  State<_ChannelPickerSheet> createState() => _ChannelPickerSheetState();
}

class _ChannelPickerSheetState extends State<_ChannelPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _channels = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    setState(() => _loading = true);
    final res = await ApiService.instance.searchChannelsForGiveaway(q);
    if (!mounted) return;
    setState(() {
      _channels = res;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.7,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Выберите канал',
              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _search,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Поиск канала...',
                hintStyle: const TextStyle(color: Colors.white38),
                prefixIcon: const Icon(Icons.search_rounded, color: Colors.white54),
                filled: true,
                fillColor: const Color(0xFF2C2C2E),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: _channels.length,
                    itemBuilder: (_, idx) {
                      final ch = _channels[idx];
                      final avatar = AppConstants.formatMediaUrl(ch['avatar']?.toString());
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF2C2C2E),
                          backgroundImage: avatar.isNotEmpty ? NetworkImage(avatar) : null,
                          child: avatar.isEmpty
                              ? Text(
                                  (ch['title'] ?? 'C').toString().characters.first.toUpperCase(),
                                  style: const TextStyle(color: Colors.white),
                                )
                              : null,
                        ),
                        title: Text(
                          (ch['title'] ?? 'Канал').toString(),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '@${ch['username'] ?? ''} • ${ch['subscribers_count'] ?? 0} подп.',
                          style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                        ),
                        onTap: () => Navigator.of(context).pop(ch),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
