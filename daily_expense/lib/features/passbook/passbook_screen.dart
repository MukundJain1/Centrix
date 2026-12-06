import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/colors.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
import '../expenses/widgets/quick_log_sheet.dart';
import '../expenses/widgets/recategorize_sheet.dart';
import '../settings/app_settings.dart';
import '../summary/summary_calc.dart';

class PassbookScreen extends StatefulWidget {
  const PassbookScreen({super.key});

  @override
  State<PassbookScreen> createState() => _PassbookScreenState();
}

class _PassbookScreenState extends State<PassbookScreen> {
  String _flow = 'all'; // 'all' | 'expense' | 'income' | 'moved'
  String _timeline = 'this_month';
  late int _selectedYear = DateTime.now().year;
  late int _selectedMonth = DateTime.now().month;
  String? _paymentMode;

  final _searchCtrl = TextEditingController();
  bool _loading = false;
  bool _revealMasked = false;
  int _reqSeq = 0;

  String _windowLabel = 'This Month';
  double _spendingTotal = 0;
  double _incomeTotal = 0;
  double _movedTotal = 0;
  List<Expense> _remoteTransactions = [];
  bool _hasRemote = false;

  @override
  void initState() {
    super.initState();
    ExpenseRepository.instance.addListener(_onRepoChanged);
    _loadPassbook();
  }

  @override
  void dispose() {
    ExpenseRepository.instance.removeListener(_onRepoChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onRepoChanged() {
    _loadPassbook();
  }

  Future<void> _loadPassbook() async {
    final seq = ++_reqSeq;
    setState(() => _loading = true);

    final raw = await ExpenseRepository.instance.fetchPassbook(
      flow: _flow,
      timeline: _timeline,
      year: _selectedYear,
      month: _selectedMonth,
      paymentMode: _paymentMode,
      query: _searchCtrl.text,
    );

    if (!mounted || seq != _reqSeq) return;
    setState(() {
      _loading = false;
      if (raw != null) {
        _hasRemote = true;
        _windowLabel = (raw['window_label'] as String?) ?? 'This Month';
        _spendingTotal = (raw['spending_total'] as num?)?.toDouble() ?? 0;
        _incomeTotal = (raw['income_total'] as num?)?.toDouble() ?? 0;
        _movedTotal = (raw['moved_total'] as num?)?.toDouble() ?? 0;
        _remoteTransactions = ((raw['transactions'] as List<dynamic>?) ?? [])
            .map((e) => Expense.fromJson(e as Map<String, dynamic>))
            .toList();
      }
    });
  }

  void _setFlow(String next) {
    if (_flow == next) return;
    HapticFeedback.selectionClick();
    setState(() => _flow = next);
    _loadPassbook();
  }

  String _modeLabel(String? mode) {
    switch (mode) {
      case 'upi':
        return 'UPI';
      case 'cash':
        return 'Cash';
      case 'card':
        return 'Card';
      case 'bank':
        return 'Bank';
      default:
        return 'All Modes';
    }
  }

  List<Color> _cardGradientForFlow() {
    switch (_flow) {
      case 'income':
        return AppColors.voltCardGradient;
      case 'moved':
        return AppColors.lavenderCardGradient;
      default:
        return AppColors.mintCardGradient;
    }
  }

  Future<void> _openFilterSheet() async {
    final all = ExpenseRepository.instance.all;
    final activeMonths = <String>{
      for (final e in all)
        '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}',
    };
    var pickerYear = _selectedYear;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => LiquidGlassBox(
          borderRadius: 30,
          color: const Color(0xE6181A22),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.sheetHandle,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Filter Passbook',
                        style: AppText.displayFont(fontSize: 19),
                      ),
                      if (_paymentMode != null || _timeline != 'this_month')
                        TextButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            setState(() {
                              _paymentMode = null;
                              _timeline = 'this_month';
                            });
                            _loadPassbook();
                          },
                          child: const Text(
                            'Reset',
                            style: TextStyle(color: AppColors.secondaryAccent),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'PAYMENT TYPE',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in const [
                        (null, 'All'),
                        ('upi', 'UPI'),
                        ('cash', 'Cash'),
                        ('card', 'Card'),
                        ('bank', 'Bank'),
                      ])
                        ChoiceChip(
                          label: Text(m.$2),
                          selected: _paymentMode == m.$1,
                          showCheckmark: false,
                          onSelected: (_) {
                            setState(() => _paymentMode = m.$1);
                            setSheetState(() {});
                            _loadPassbook();
                          },
                          backgroundColor: AppColors.inputSurface,
                          selectedColor: AppColors.secondaryAccent,
                          side: BorderSide.none,
                          labelStyle: TextStyle(
                            color: _paymentMode == m.$1
                                ? AppColors.textOnPastel
                                : AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'TIME PERIOD',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in const [
                        ('this_week', 'This Week'),
                        ('this_month', 'This Month'),
                        ('last_month', 'Last Month'),
                        ('all', 'All Time'),
                      ])
                        ChoiceChip(
                          label: Text(t.$2),
                          selected: _timeline == t.$1,
                          showCheckmark: false,
                          onSelected: (_) {
                            setState(() => _timeline = t.$1);
                            setSheetState(() {});
                            _loadPassbook();
                          },
                          backgroundColor: AppColors.inputSurface,
                          selectedColor: AppColors.primaryAccent,
                          side: BorderSide.none,
                          labelStyle: TextStyle(
                            color: _timeline == t.$1
                                ? AppColors.textOnPastel
                                : AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'SPECIFIC MONTH',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                setSheetState(() => pickerYear--),
                            icon: const Icon(
                              Icons.chevron_left_rounded,
                              color: AppColors.secondaryAccent,
                            ),
                          ),
                          Text(
                            '$pickerYear',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                setSheetState(() => pickerYear++),
                            icon: const Icon(
                              Icons.chevron_right_rounded,
                              color: AppColors.secondaryAccent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 12,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 2.2,
                    ),
                    itemBuilder: (ctx, idx) {
                      final m = idx + 1;
                      final key =
                          '$pickerYear-${m.toString().padLeft(2, '0')}';
                      final hasData = activeMonths.contains(key);
                      final isCurrent = _timeline == 'month' &&
                          pickerYear == _selectedYear &&
                          m == _selectedMonth;

                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() {
                            _timeline = 'month';
                            _selectedYear = pickerYear;
                            _selectedMonth = m;
                          });
                          _loadPassbook();
                        },
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isCurrent
                                ? AppColors.secondaryAccent
                                : AppColors.inputSurface,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            SummaryCalc.monthNames[idx],
                            style: TextStyle(
                              color: isCurrent
                                  ? AppColors.textOnPastel
                                  : hasData
                                      ? AppColors.textPrimary
                                      : AppColors.textMuted,
                              fontSize: 13,
                              fontWeight: isCurrent || hasData
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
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
      ),
    );
  }

  String _fmt(AppSettings s, double amount) {
    if (s.hideBalances && !_revealMasked) return '••••';
    return s.money(amount);
  }

  String _dayHeader(DateTime d) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(d, now)) return 'Today';
    if (DateUtils.isSameDay(d, now.subtract(const Duration(days: 1)))) {
      return 'Yesterday';
    }
    return '${d.day} ${SummaryCalc.monthNames[d.month - 1]}';
  }

  String _formatTime(DateTime d) {
    final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final minute = d.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  String _humanTitle(Expense tx) {
    final m = tx.merchant.trim();
    if (m.contains('@')) {
      final handle = m
          .split('@')
          .first
          .replaceAll(RegExp(r'[._-]+'), ' ')
          .replaceAll(RegExp(r'\d+$'), '')
          .trim();
      if (handle.length >= 2) {
        return handle
            .split(' ')
            .where((w) => w.isNotEmpty)
            .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
            .join(' ');
      }
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.instance;
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 360 ? 16.0 : 20.0;

    final txns = _hasRemote
        ? _remoteTransactions
        : ExpenseRepository.instance.all.where((t) {
            if (_flow != 'all' && t.txType != _flow) return false;
            if (_paymentMode != null && t.paymentMode != _paymentMode) {
              return false;
            }
            return true;
          }).toList();

    final hasCustomFilter = _paymentMode != null || _timeline != 'this_month';
    final cardGradient = _cardGradientForFlow();
    final heroAmount = _flow == 'income'
        ? _incomeTotal
        : _flow == 'moved'
            ? _movedTotal
            : _spendingTotal;
    final heroTitle = _flow == 'income'
        ? 'Total Income'
        : _flow == 'moved'
            ? 'Total Moved'
            : 'Total Spends';

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: RefreshIndicator(
          color: AppColors.secondaryAccent,
          backgroundColor: AppColors.inputSurface,
          onRefresh: () async {
            await ExpenseRepository.instance.load(force: true);
            await _loadPassbook();
          },
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 16),
                sliver: SliverList.list(
                  children: [
                    // 1. Liquid Glass Segmented Control
                    LiquidGlassBox(
                      borderRadius: 16,
                      padding: const EdgeInsets.all(4),
                      child: Row(
                        children: [
                          for (final item in const [
                            ('all', 'All'),
                            ('expense', 'Spends'),
                            ('income', 'Income'),
                            ('moved', 'Moved'),
                          ])
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _setFlow(item.$1),
                                behavior: HitTestBehavior.opaque,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: _flow == item.$1
                                        ? AppColors.secondaryAccent
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Center(
                                    child: Text(
                                      item.$2,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: _flow == item.$1
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _flow == item.$1
                                            ? AppColors.textOnPastel
                                            : AppColors.textMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 2. 3D Floating Pastel Cash-Flow Card
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: cardGradient,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: cardGradient.first.withValues(alpha: 0.16),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _paymentMode == null
                                    ? _windowLabel.toUpperCase()
                                    : '${_windowLabel.toUpperCase()} · ${_modeLabel(_paymentMode).toUpperCase()}',
                                style: TextStyle(
                                  color: AppColors.textOnPastel
                                      .withValues(alpha: 0.72),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                ),
                              ),
                              if (s.hideBalances)
                                GestureDetector(
                                  onTap: () => setState(
                                      () => _revealMasked = !_revealMasked),
                                  child: Icon(
                                    _revealMasked
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    size: 17,
                                    color: AppColors.textOnPastel,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            heroTitle,
                            style: TextStyle(
                              color: AppColors.textOnPastel
                                  .withValues(alpha: 0.72),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _fmt(s, heroAmount),
                              style: AppText.displayFont(
                                fontSize: 32,
                                color: AppColors.textOnPastel,
                                letterSpacing: -0.8,
                                tabular: true,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  AppColors.textOnPastel.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _miniStat(
                                    'Spends',
                                    _fmt(s, _spendingTotal),
                                  ),
                                ),
                                Expanded(
                                  child: _miniStat(
                                    'Income',
                                    '+${_fmt(s, _incomeTotal)}',
                                  ),
                                ),
                                Expanded(
                                  child: _miniStat(
                                    'Moved',
                                    _fmt(s, _movedTotal),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 3. Search + Filter Button
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => _loadPassbook(),
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 19,
                                color: AppColors.textMuted,
                              ),
                              suffixIcon: _searchCtrl.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 17,
                                        color: AppColors.textMuted,
                                      ),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        _loadPassbook();
                                      },
                                    )
                                  : null,
                              hintText: 'Search transactions',
                              hintStyle: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 14,
                              ),
                              filled: true,
                              fillColor: AppColors.inputSurface,
                              isDense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: _openFilterSheet,
                          child: Container(
                            height: 46,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: hasCustomFilter
                                  ? AppColors.secondaryAccent
                                  : AppColors.inputSurface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.hairline),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 19,
                                  color: hasCustomFilter
                                      ? AppColors.textOnPastel
                                      : AppColors.textPrimary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  hasCustomFilter ? 'Filtered' : 'Filter',
                                  style: TextStyle(
                                    color: hasCustomFilter
                                        ? AppColors.textOnPastel
                                        : AppColors.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_loading) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(
                        minHeight: 2,
                        color: AppColors.secondaryAccent,
                        backgroundColor: Colors.transparent,
                      ),
                    ],
                  ],
                ),
              ),

              // 4. Individual Separated 3D Floating Cards (Spends & Income)
              if (txns.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 40,
                        horizontal: 20,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.inputSurface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.hairline),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.receipt_long_outlined,
                            size: 36,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'No entries found',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Try changing filters or tap + to add an entry.',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12.5,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextButton.icon(
                            onPressed: () => showQuickLogSheet(
                              context,
                              initialType:
                                  _flow == 'income' ? 'income' : 'expense',
                            ),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Add Entry'),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.secondaryAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  sliver: SliverList.builder(
                    itemCount: txns.length,
                    itemBuilder: (context, idx) {
                      final tx = txns[idx];
                      final header = _dayHeader(tx.date);
                      final showHeader =
                          idx == 0 || _dayHeader(txns[idx - 1].date) != header;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showHeader)
                            Padding(
                              padding: EdgeInsets.only(
                                left: 4,
                                top: idx == 0 ? 0 : 12,
                                bottom: 10,
                              ),
                              child: Text(
                                header,
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Scroll3dCard(
                              child: _floatingPassbookCard(context, s, tx),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 110)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppColors.textOnPastel.withValues(alpha: 0.68),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: AppText.displayFont(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textOnPastel,
              letterSpacing: -0.2,
              tabular: true,
            ),
          ),
        ),
      ],
    );
  }

  IconData _iconForIncomeCategory(String cat) {
    switch (cat) {
      case 'Salary':
        return Icons.work_outline_rounded;
      case 'Refund':
        return Icons.keyboard_return_rounded;
      case 'Cashback & Interest':
        return Icons.redeem_rounded;
      default:
        return Icons.south_rounded;
    }
  }

  /// Individual Floating 3D Card for each Spend/Income entry
  Widget _floatingPassbookCard(BuildContext context, AppSettings s, Expense tx) {
    final meta = ExpenseCategories.of(tx.category);
    final isInc = tx.isIncome;
    final isMoved = tx.isMoved || !meta.countsAsExpense;

    final badgeBg = isInc
        ? AppColors.secondaryAccent
        : isMoved
            ? AppColors.tertiaryAccent
            : AppColors.primaryAccent;

    final amountColor = isInc
        ? AppColors.secondaryAccent
        : isMoved
            ? AppColors.textMuted
            : AppColors.textPrimary;

    final amountPrefix = isInc ? '+ ' : (isMoved ? '' : '- ');
    final titleText = _humanTitle(tx);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => showRecategorizeSheet(context, tx),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF21242E),
              Color(0xFF171920),
            ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.36),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: badgeBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                isInc ? _iconForIncomeCategory(tx.category) : meta.icon,
                color: AppColors.textOnPastel,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 15.5,
                      letterSpacing: -0.1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${tx.category} · ${tx.paymentModeLabel} · ${_formatTime(tx.date)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '$amountPrefix${_fmt(s, tx.amount)}',
              style: AppText.displayFont(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: amountColor,
                letterSpacing: -0.2,
                tabular: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
