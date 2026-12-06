import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/app_snackbar.dart';
import '../../settings/app_settings.dart';
import '../expense.dart';
import '../expense_repository.dart';

Future<void> showQuickLogSheet(
  BuildContext context, {
  DateTime? initialDate,
  String initialType = 'expense',
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => _QuickLogSheet(
      initialDate: initialDate ?? DateTime.now(),
      initialType: initialType,
    ),
  );
}

class _QuickLogSheet extends StatefulWidget {
  const _QuickLogSheet({
    required this.initialDate,
    required this.initialType,
  });

  final DateTime initialDate;
  final String initialType;

  @override
  State<_QuickLogSheet> createState() => _QuickLogSheetState();
}

class _QuickLogSheetState extends State<_QuickLogSheet> {
  late String _txType = widget.initialType;
  String _paymentMode = 'upi';
  late String _category =
      widget.initialType == 'income' ? 'Salary' : 'Food';
  late DateTime _date = widget.initialDate;

  final _amountCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  bool _isFixedBill = false;
  int _spreadMonths = 1;
  bool _saving = false;

  static const _incomeCategories = [
    'Salary',
    'Refund',
    'Cashback & Interest',
    'Other Income',
  ];

  @override
  void dispose() {
    _amountCtrl.dispose();
    _merchantCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _setType(String next) {
    if (_txType == next) return;
    HapticFeedback.selectionClick();
    setState(() {
      _txType = next;
      if (next == 'income') {
        _category = _incomeCategories.first;
        _isFixedBill = false;
        _spreadMonths = 1;
      } else if (next == 'moved') {
        _category = 'Transfer';
        _isFixedBill = false;
        _spreadMonths = 1;
      } else {
        final expCats = ExpenseCategories.allWithOther
            .where((c) => c.countsAsExpense)
            .toList();
        _category = expCats.isNotEmpty ? expCats.first.name : 'Food';
      }
    });
  }

  Color get _typeAccent {
    if (_txType == 'income') return AppColors.primaryAccent;
    if (_txType == 'moved') return AppColors.tertiaryAccent;
    return AppColors.secondaryAccent;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (dCtx, child) => Theme(
        data: Theme.of(dCtx).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppColors.secondaryAccent,
            surface: AppColors.inputSurface,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _date = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _date.hour,
          _date.minute,
        );
      });
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    final rawAmt = _amountCtrl.text.trim().replaceAll(',', '');
    final amount = double.tryParse(rawAmt);
    if (amount == null || amount <= 0) {
      AppSnackbar.warning(context, 'Enter a valid amount.');
      return;
    }

    final merchant = _merchantCtrl.text.trim().isEmpty
        ? _category
        : _merchantCtrl.text.trim();

    setState(() => _saving = true);
    try {
      await ExpenseRepository.instance.record(
        amount: amount,
        merchant: merchant,
        category: _category,
        txType: _txType,
        paymentMode: _paymentMode,
        occurredAt: _date,
        note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        isFixedBill: _txType == 'expense' ? _isFixedBill : false,
        spreadMonths: _txType == 'expense' && !_isFixedBill ? _spreadMonths : 1,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pop(context);
      AppSnackbar.success(
        context,
        'Logged ${AppSettings.instance.money(amount)} ($merchant)',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, 'Could not save entry.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final s = AppSettings.instance;
    final expenseCats = ExpenseCategories.allWithOther
        .where((c) => c.countsAsExpense)
        .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: LiquidGlassBox(
        borderRadius: 30,
        color: const Color(0xEC181A22),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Quick Entry',
                      style: AppText.displayFont(fontSize: 20),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _pickDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.inputSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.calendar_today_rounded,
                              size: 13,
                              color: AppColors.secondaryAccent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              DateUtils.isSameDay(_date, DateTime.now())
                                  ? 'Today'
                                  : '${_date.day}/${_date.month}/${_date.year}',
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // 1. Segmented Flow Selector (`Spend` · `Income` · `Moved`)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.inputSurface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      for (final item in const [
                        ('expense', 'Spend', AppColors.secondaryAccent),
                        ('income', 'Income', AppColors.primaryAccent),
                        ('moved', 'Moved', AppColors.tertiaryAccent),
                      ])
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _setType(item.$1),
                            behavior: HitTestBehavior.opaque,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _txType == item.$1
                                    ? item.$3
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: Text(
                                  item.$2,
                                  style: TextStyle(
                                    color: _txType == item.$1
                                        ? AppColors.textOnPastel
                                        : AppColors.textMuted,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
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

                // 2. Hero Amount Card
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  decoration: BoxDecoration(
                    color: AppColors.inputSurface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _typeAccent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(
                        s.currency,
                        style: AppText.displayFont(
                          fontSize: 30,
                          color: _typeAccent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _amountCtrl,
                          autofocus: true,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: AppText.displayFont(
                            fontSize: 34,
                            color: _typeAccent,
                            tabular: true,
                          ),
                          decoration: InputDecoration(
                            hintText: '0',
                            hintStyle: TextStyle(
                              color: AppColors.textMuted.withValues(alpha: 0.35),
                              fontSize: 34,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 3. Merchant / Payee
                TextField(
                  controller: _merchantCtrl,
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14.5,
                  ),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(
                      Icons.storefront_outlined,
                      size: 19,
                      color: AppColors.textMuted,
                    ),
                    hintText: _txType == 'income'
                        ? 'Source (e.g. Salary, Cashback)'
                        : 'Where did you pay? (e.g. Chai Point, Metro)',
                    hintStyle: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13.5,
                    ),
                    filled: true,
                    fillColor: AppColors.inputSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Optional Note
                TextField(
                  controller: _noteCtrl,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                  ),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(
                      Icons.notes_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                    hintText: 'Note (optional)',
                    hintStyle: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                    ),
                    filled: true,
                    fillColor: AppColors.inputSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 4. Payment Mode Pills
                const Text(
                  'PAYMENT MODE',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final m in const [
                      ('upi', 'UPI', Icons.qr_code_rounded),
                      ('cash', 'Cash', Icons.payments_outlined),
                      ('card', 'Card', Icons.credit_card_rounded),
                      ('bank', 'Bank', Icons.account_balance_outlined),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _paymentMode = m.$1);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: _paymentMode == m.$1
                                    ? AppColors.primaryAccent
                                    : AppColors.inputSurface,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    m.$3,
                                    size: 14,
                                    color: _paymentMode == m.$1
                                        ? AppColors.textOnPastel
                                        : AppColors.textMuted,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    m.$2,
                                    style: TextStyle(
                                      color: _paymentMode == m.$1
                                          ? AppColors.textOnPastel
                                          : AppColors.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),

                // 5. Category Chips
                if (_txType != 'moved') ...[
                  const Text(
                    'CATEGORY',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_txType == 'income')
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final cat in _incomeCategories)
                          ChoiceChip(
                            label: Text(cat),
                            selected: _category == cat,
                            showCheckmark: false,
                            onSelected: (_) =>
                                setState(() => _category = cat),
                            backgroundColor: AppColors.inputSurface,
                            selectedColor: AppColors.primaryAccent,
                            side: BorderSide.none,
                            labelStyle: TextStyle(
                              color: _category == cat
                                  ? AppColors.textOnPastel
                                  : AppColors.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in expenseCats)
                          ChoiceChip(
                            avatar: Icon(
                              c.icon,
                              size: 14,
                              color: _category == c.name
                                  ? AppColors.textOnPastel
                                  : c.color,
                            ),
                            label: Text(c.name),
                            selected: _category == c.name,
                            showCheckmark: false,
                            onSelected: (_) =>
                                setState(() => _category = c.name),
                            backgroundColor: AppColors.inputSurface,
                            selectedColor: AppColors.secondaryAccent,
                            side: BorderSide.none,
                            labelStyle: TextStyle(
                              color: _category == c.name
                                  ? AppColors.textOnPastel
                                  : AppColors.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 12),
                ],

                // 6. Baseline Exclusion & Multi-Month Split (for Spends)
                if (_txType == 'expense') ...[
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.inputSurface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: SwitchListTile(
                      dense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 14),
                      activeThumbColor: AppColors.textOnPastel,
                      activeTrackColor: AppColors.tertiaryAccent,
                      title: const Text(
                        'Already in Baseline (Fixed Bill)',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Exclude from today’s daily budget burn',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11.5,
                        ),
                      ),
                      value: _isFixedBill,
                      onChanged: (v) => setState(() => _isFixedBill = v),
                    ),
                  ),
                  if (!_isFixedBill) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'SPLIT ACROSS MONTHS',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                          ),
                        ),
                        Row(
                          children: [
                            for (final m in const [1, 2, 3, 6])
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: ChoiceChip(
                                  label: Text(m == 1 ? '1m' : '${m}m'),
                                  selected: _spreadMonths == m,
                                  showCheckmark: false,
                                  onSelected: (_) =>
                                      setState(() => _spreadMonths = m),
                                  backgroundColor: AppColors.inputSurface,
                                  selectedColor: AppColors.primaryAccent,
                                  side: BorderSide.none,
                                  labelStyle: TextStyle(
                                    color: _spreadMonths == m
                                        ? AppColors.textOnPastel
                                        : AppColors.textMuted,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: 16),

                // 7. Submit Button
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _typeAccent,
                      foregroundColor: AppColors.textOnPastel,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      _saving ? 'Saving...' : 'Save Entry',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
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
}
