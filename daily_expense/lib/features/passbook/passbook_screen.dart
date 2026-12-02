import 'package:flutter/material.dart';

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
  String? _paymentMode; // null = All Modes | 'upi' | 'cash' | 'card' | 'bank'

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
    setState(() => _flow = next);
    _loadPassbook();
  }

  void _setPaymentMode(String? nextMode) {
    if (_paymentMode == nextMode) return;
    setState(() => _paymentMode = nextMode);
    _loadPassbook();
  }

  void _setTimeline(String next) {
    setState(() => _timeline = next);
    _loadPassbook();
  }

  void _stepMonth(int delta) {
    final dt = DateTime(_selectedYear, _selectedMonth + delta, 1);
    setState(() {
      _timeline = 'month';
      _selectedYear = dt.year;
      _selectedMonth = dt.month;
    });
    _loadPassbook();
  }

  Future<void> _pickMonthYearSheet() async {
    final all = ExpenseRepository.instance.all;
    final activeMonths = <String>{
      for (final e in all)
        '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}',
    };
    var pickerYear = _selectedYear;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
          decoration: const BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.sheetHandle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => setSheetState(() => pickerYear--),
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        color: AppColors.primaryAccent,
                      ),
                    ),
                    Text(
                      '$pickerYear',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      onPressed: () => setSheetState(() => pickerYear++),
                      icon: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.primaryAccent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: 12,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.1,
                  ),
                  itemBuilder: (ctx, idx) {
                    final m = idx + 1;
                    final key = '$pickerYear-${m.toString().padLeft(2, '0')}';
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
                              ? AppColors.primaryAccent
                              : AppColors.inputSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: hasData
                                ? AppColors.primaryAccent.withValues(alpha: 0.5)
                                : Colors.white.withValues(alpha: 0.05),
                          ),
                        ),
                        child: Text(
                          SummaryCalc.monthNames[idx],
                          style: TextStyle(
                            color: isCurrent
                                ? AppColors.background
                                : hasData
                                    ? AppColors.textPrimary
                                    : AppColors.textMuted,
                            fontWeight: isCurrent || hasData
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _setTimeline('all');
                  },
                  child: const Text(
                    'Show All Time History',
                    style: TextStyle(
                      color: AppColors.secondaryAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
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
    return '${d.day} ${SummaryCalc.monthNames[d.month - 1]} ${d.year}';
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

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: RefreshIndicator(
          color: AppColors.primaryAccent,
          backgroundColor: AppColors.inputSurface,
          onRefresh: () async {
            await ExpenseRepository.instance.load(force: true);
            await _loadPassbook();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
            children: [
              // 1. Flow Tabs: All | Spends | Income | Moved
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(24),
                ),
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
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: _flow == item.$1
                                  ? AppColors.primaryAccent
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Center(
                              child: Text(
                                item.$2,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: _flow == item.$1
                                      ? AppColors.background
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
              const SizedBox(height: 10),
              // 2. Timeline Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final t in const [
                      ('this_week', 'This Week'),
                      ('this_month', 'This Month'),
                      ('last_month', 'Last Month'),
                      ('all', 'All Time'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(t.$2),
                          selected: _timeline == t.$1,
                          showCheckmark: false,
                          onSelected: (_) => _setTimeline(t.$1),
                          backgroundColor: AppColors.inputSurface,
                          selectedColor: AppColors.secondaryAccent
                              .withValues(alpha: 0.2),
                          side: BorderSide(
                            color: _timeline == t.$1
                                ? AppColors.secondaryAccent
                                : Colors.white.withValues(alpha: 0.06),
                          ),
                          labelStyle: TextStyle(
                            color: _timeline == t.$1
                                ? AppColors.secondaryAccent
                                : AppColors.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ActionChip(
                      avatar: const Icon(
                        Icons.calendar_month_outlined,
                        size: 15,
                        color: AppColors.primaryAccent,
                      ),
                      label: Text(
                        _timeline == 'month'
                            ? '${SummaryCalc.monthNames[_selectedMonth - 1]} $_selectedYear'
                            : 'Pick Month',
                      ),
                      onPressed: _pickMonthYearSheet,
                      backgroundColor: _timeline == 'month'
                          ? AppColors.primaryAccent.withValues(alpha: 0.18)
                          : AppColors.inputSurface,
                      side: BorderSide(
                        color: _timeline == 'month'
                            ? AppColors.primaryAccent
                            : Colors.white.withValues(alpha: 0.08),
                      ),
                      labelStyle: const TextStyle(
                        color: AppColors.primaryAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (_timeline == 'month') ...[
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.inputSurface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () => _stepMonth(-1),
                        icon: const Icon(
                          Icons.chevron_left_rounded,
                          color: AppColors.primaryAccent,
                        ),
                      ),
                      Text(
                        '${SummaryCalc.monthNames[_selectedMonth - 1]} $_selectedYear',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        onPressed: () => _stepMonth(1),
                        icon: const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.primaryAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // 3. Cash-Flow Summary Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.05),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Passbook · $_windowLabel',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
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
                              size: 16,
                              color: AppColors.textMuted,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _flowStat(
                            'Spends',
                            _fmt(s, _spendingTotal),
                            AppColors.danger,
                          ),
                        ),
                        Expanded(
                          child: _flowStat(
                            'Income',
                            _fmt(s, _incomeTotal),
                            AppColors.success,
                          ),
                        ),
                        Expanded(
                          child: _flowStat(
                            'Moved',
                            _fmt(s, _movedTotal),
                            AppColors.warning,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // 4. Search Bar
              TextField(
                controller: _searchCtrl,
                onChanged: (_) => _loadPassbook(),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13.5,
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
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                          onPressed: () {
                            _searchCtrl.clear();
                            _loadPassbook();
                          },
                        )
                      : null,
                  hintText: _flow == 'income'
                      ? 'Search sender, salary, refund...'
                      : 'Search payee, category or note...',
                  hintStyle: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                  ),
                  filled: true,
                  fillColor: AppColors.inputSurface,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // 5. Payment Mode Filter Chips: All Modes | UPI | Cash | Card | Bank
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final m in const [
                      (null, 'All Modes'),
                      ('upi', 'UPI'),
                      ('cash', 'Cash'),
                      ('card', 'Card'),
                      ('bank', 'Bank'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(m.$2),
                          selected: _paymentMode == m.$1,
                          showCheckmark: false,
                          onSelected: (_) => _setPaymentMode(m.$1),
                          backgroundColor: AppColors.inputSurface,
                          selectedColor: AppColors.primaryAccent
                              .withValues(alpha: 0.2),
                          side: BorderSide(
                            color: _paymentMode == m.$1
                                ? AppColors.primaryAccent
                                : Colors.white.withValues(alpha: 0.06),
                          ),
                          labelStyle: TextStyle(
                            color: _paymentMode == m.$1
                                ? AppColors.primaryAccent
                                : AppColors.textMuted,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Tap any card to change its payment type (UPI, Cash, Card, Bank) or category.',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
              if (_loading) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: AppColors.primaryAccent,
                  backgroundColor: Colors.transparent,
                ),
              ],
              const SizedBox(height: 12),
              // 6. Grouped Transaction Feed
              if (txns.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.menu_book_outlined,
                        size: 42,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'No passbook entries here',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Tap + to log cash, income or a transfer.',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: () => showQuickLogSheet(
                          context,
                          initialType:
                              _flow == 'income' ? 'income' : 'expense',
                        ),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Entry'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryAccent,
                          foregroundColor: AppColors.background,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ..._buildGroupedFeed(context, s, txns),
            ],
          ),
        ),
      ),
    );
  }

  Widget _flowStat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildGroupedFeed(
    BuildContext context,
    AppSettings s,
    List<Expense> txns,
  ) {
    final widgets = <Widget>[];
    String? lastHeader;

    for (final tx in txns) {
      final header = _dayHeader(tx.date);
      if (header != lastHeader) {
        lastHeader = header;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            child: Text(
              header,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.6,
              ),
            ),
          ),
        );
      }
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _passbookTile(context, s, tx),
        ),
      );
    }
    return widgets;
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
        return Icons.people_alt_outlined;
    }
  }

  Widget _passbookTile(BuildContext context, AppSettings s, Expense tx) {
    final meta = ExpenseCategories.of(tx.category);
    final isInc = tx.isIncome;
    final isMoved = tx.isMoved || !meta.countsAsExpense;

    final amountColor = isInc
        ? AppColors.success
        : isMoved
            ? AppColors.warning
            : AppColors.danger;

    final amountPrefix = isInc
        ? '+'
        : isMoved
            ? ''
            : '-';

    final titleText = _humanTitle(tx);
    final subtitleLabel = tx.category;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => showRecategorizeSheet(context, tx),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.inputSurface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: (isInc ? AppColors.success : meta.color)
                    .withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isInc ? _iconForIncomeCategory(tx.category) : meta.icon,
                color: isInc ? AppColors.success : meta.color,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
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
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '$subtitleLabel · ${_formatTime(tx.date)}',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tx.paymentModeLabel,
                          style: const TextStyle(
                            color: AppColors.secondaryAccent,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (tx.isFixedBill)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.secondaryAccent
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Baseline',
                            style: TextStyle(
                              color: AppColors.secondaryAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (tx.spreadMonths > 1)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color:
                                AppColors.primaryAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${tx.spreadMonths}m split',
                            style: const TextStyle(
                              color: AppColors.primaryAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (tx.payeeVpa != null && tx.payeeVpa!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      tx.payeeVpa!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textMuted.withValues(alpha: 0.72),
                        fontSize: 11,
                      ),
                    ),
                  ],
                  if (tx.note != null && tx.note!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      tx.note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textMuted.withValues(alpha: 0.85),
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$amountPrefix${_fmt(s, tx.amount)}',
              style: TextStyle(
                color: amountColor,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
