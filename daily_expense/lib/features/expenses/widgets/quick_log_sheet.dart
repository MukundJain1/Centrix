import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/app_snackbar.dart';
import '../../settings/app_settings.dart';
import '../expense.dart';
import '../expense_repository.dart';
import 'create_category_sheet.dart';

Future<Expense?> showQuickLogSheet(
  BuildContext context, {
  String initialType = 'expense',
  DateTime? initialDate,
}) {
  return showModalBottomSheet<Expense>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _QuickLogSheet(
      initialType: initialType,
      initialDate: initialDate,
    ),
  );
}

class _QuickLogSheet extends StatefulWidget {
  const _QuickLogSheet({
    this.initialType = 'expense',
    this.initialDate,
  });

  final String initialType;
  final DateTime? initialDate;

  @override
  State<_QuickLogSheet> createState() => _QuickLogSheetState();
}

class _QuickLogSheetState extends State<_QuickLogSheet> {
  final _amountCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  late String _txType = widget.initialType;
  String _paymentMode = 'cash';
  String _selectedCategory = 'Food';
  bool _isFixedBill = false;
  int _spreadMonths = 1;
  late DateTime _selectedDate = widget.initialDate ?? DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _switchType(String next) {
    if (_txType == next) return;
    HapticFeedback.selectionClick();
    setState(() {
      _txType = next;
      if (next == 'income') {
        _paymentMode = 'bank';
        _selectedCategory = 'Other';
        _isFixedBill = false;
        _spreadMonths = 1;
      } else if (next == 'moved') {
        _paymentMode = 'bank';
        _selectedCategory = 'Friends & Family';
        _isFixedBill = false;
        _spreadMonths = 1;
      } else {
        _paymentMode = 'cash';
        _selectedCategory = 'Food';
      }
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppColors.primaryAccent,
            surface: AppColors.inputSurface,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _selectedDate.hour,
          _selectedDate.minute,
        );
      });
    }
  }

  Future<void> _addCustomCategory() async {
    final created = await showCreateCategorySheet(context);
    if (created != null && mounted) {
      setState(() => _selectedCategory = created.name);
    }
  }

  Future<void> _submit() async {
    final rawAmt = _amountCtrl.text.trim().replaceAll(',', '');
    final amount = double.tryParse(rawAmt);
    if (amount == null || amount <= 0) {
      AppSnackbar.warning(context, 'Enter a valid amount greater than 0.');
      return;
    }

    var merchant = _titleCtrl.text.trim();
    if (merchant.isEmpty) {
      if (_txType == 'income') {
        merchant = 'Income';
      } else if (_txType == 'moved') {
        merchant = 'Self Transfer';
      } else {
        merchant = _selectedCategory;
      }
    }

    if (_saving) return;
    setState(() => _saving = true);

    try {
      final saved = await ExpenseRepository.instance.record(
        amount: amount,
        merchant: merchant,
        category: _selectedCategory,
        txType: _txType,
        paymentMode: _paymentMode,
        note: _noteCtrl.text.trim(),
        isFixedBill: _txType == 'expense' ? _isFixedBill : false,
        spreadMonths: _txType == 'expense' ? _spreadMonths : 1,
        source: 'manual',
        occurredAt: _selectedDate,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();

      final s = AppSettings.instance;
      final alert = saved.budgetAlert;
      if (alert != null) {
        if (alert.isExceeded) {
          AppSnackbar.warning(
            context,
            'Logged! Heads up: ${alert.category} crossed its ${s.money(alert.monthlyLimit)} monthly cap (${s.money(alert.spentThisMonth)} spent).',
          );
        } else {
          AppSnackbar.warning(
            context,
            'Logged! ${alert.category} reached ${alert.usedPct}% of your ${s.money(alert.monthlyLimit)} monthly limit.',
          );
        }
      } else {
        final verb = _txType == 'income'
            ? 'Income'
            : _txType == 'moved'
                ? 'Transfer'
                : 'Spend';
        AppSnackbar.success(context, '$verb of ${s.money(amount)} logged!');
      }

      Navigator.pop(context, saved);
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
    final s = AppSettings.instance;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 18.0 : 24.0;
    final categories = ExpenseCategories.allWithOther;

    final accent = _txType == 'income'
        ? AppColors.success
        : _txType == 'moved'
            ? AppColors.warning
            : AppColors.primaryAccent;

    final isToday = DateUtils.isSameDay(_selectedDate, DateTime.now());
    final dateText = isToday
        ? 'Today'
        : '${_selectedDate.day.toString().padLeft(2, '0')}/${_selectedDate.month.toString().padLeft(2, '0')}/${_selectedDate.year}';

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.92,
        ),
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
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
                    const Text(
                      'Quick Log',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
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
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.calendar_today_rounded,
                              size: 14,
                              color: AppColors.primaryAccent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              dateText,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 12.5,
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
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.inputSurface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      for (final item in const [
                        ('expense', 'Spend', AppColors.primaryAccent),
                        ('income', 'Income', AppColors.success),
                        ('moved', 'Moved', AppColors.warning),
                      ])
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _switchType(item.$1),
                            behavior: HitTestBehavior.opaque,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: _txType == item.$1
                                    ? item.$3.withValues(alpha: 0.18)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _txType == item.$1
                                      ? item.$3
                                      : Colors.transparent,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  item.$2,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                    color: _txType == item.$1
                                        ? item.$3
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
                TextField(
                  controller: _amountCtrl,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(
                    color: accent,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: InputDecoration(
                    prefixText: '${s.currency} ',
                    prefixStyle: TextStyle(
                      color: accent,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                    hintText: '0',
                    hintStyle: TextStyle(
                      color: AppColors.textMuted.withValues(alpha: 0.45),
                    ),
                    filled: true,
                    fillColor: AppColors.inputSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleCtrl,
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: _txType == 'income'
                        ? 'Source (e.g. Salary, Refund, Freelance)'
                        : _txType == 'moved'
                            ? 'Transfer label (e.g. HDFC to SBI, ATM Cash)'
                            : 'Where did you pay? (e.g. Rent, Jio Pack, Chai)',
                    hintStyle: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13.5,
                    ),
                    filled: true,
                    fillColor: AppColors.inputSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'PAYMENT ACCOUNT / MODE',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final mode in const [
                      ('upi', 'UPI', Icons.qr_code_rounded),
                      ('cash', 'Cash', Icons.payments_outlined),
                      ('card', 'Card', Icons.credit_card_rounded),
                      ('bank', 'Bank', Icons.account_balance_outlined),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () =>
                                setState(() => _paymentMode = mode.$1),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: _paymentMode == mode.$1
                                    ? accent.withValues(alpha: 0.16)
                                    : AppColors.inputSurface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _paymentMode == mode.$1
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.06),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    mode.$3,
                                    size: 17,
                                    color: _paymentMode == mode.$1
                                        ? accent
                                        : AppColors.textMuted,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    mode.$2,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: _paymentMode == mode.$1
                                          ? accent
                                          : AppColors.textMuted,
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
                if (_txType == 'expense') ...[
                  const SizedBox(height: 16),
                  const Text(
                    'CATEGORY',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ...categories.map((cat) {
                        final selected = _selectedCategory == cat.name;
                        return ChoiceChip(
                          avatar: Icon(
                            cat.icon,
                            size: 15,
                            color:
                                selected ? AppColors.background : cat.color,
                          ),
                          label: Text(cat.name),
                          selected: selected,
                          showCheckmark: false,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat.name),
                          backgroundColor: AppColors.inputSurface,
                          selectedColor: AppColors.primaryAccent,
                          labelStyle: TextStyle(
                            color: selected
                                ? AppColors.background
                                : AppColors.textPrimary,
                            fontWeight: selected
                                ? FontWeight.bold
                                : FontWeight.w500,
                            fontSize: 12.5,
                          ),
                          side: BorderSide(
                            color: selected
                                ? AppColors.primaryAccent
                                : Colors.white.withValues(alpha: 0.08),
                          ),
                        );
                      }),
                      ActionChip(
                        avatar: const Icon(
                          Icons.add_rounded,
                          size: 15,
                          color: AppColors.secondaryAccent,
                        ),
                        label: const Text('New'),
                        onPressed: _addCustomCategory,
                        backgroundColor: AppColors.inputSurface,
                        side: BorderSide(
                          color: AppColors.secondaryAccent
                              .withValues(alpha: 0.45),
                        ),
                        labelStyle: const TextStyle(
                          color: AppColors.secondaryAccent,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Compact 1-tap chips for Already in Baseline & Split Across Months
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        avatar: Icon(
                          Icons.check_circle_outline_rounded,
                          size: 15,
                          color: _isFixedBill
                              ? AppColors.background
                              : AppColors.secondaryAccent,
                        ),
                        label: const Text('Already in Baseline'),
                        selected: _isFixedBill,
                        showCheckmark: false,
                        onSelected: (v) => setState(() => _isFixedBill = v),
                        backgroundColor: AppColors.inputSurface,
                        selectedColor: AppColors.secondaryAccent,
                        labelStyle: TextStyle(
                          color: _isFixedBill
                              ? AppColors.background
                              : AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      for (final m in const [3, 4, 6, 12])
                        ChoiceChip(
                          label: Text('Split ${m}m'),
                          selected: _spreadMonths == m,
                          showCheckmark: false,
                          onSelected: (sel) =>
                              setState(() => _spreadMonths = sel ? m : 1),
                          backgroundColor: AppColors.inputSurface,
                          selectedColor: AppColors.primaryAccent,
                          labelStyle: TextStyle(
                            color: _spreadMonths == m
                                ? AppColors.background
                                : AppColors.textMuted,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _noteCtrl,
                  maxLength: 140,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                  ),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(
                      Icons.notes_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                    hintText: 'Add a note (optional, e.g. 3-month recharge)',
                    hintStyle: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                    ),
                    counterStyle: const TextStyle(color: AppColors.textMuted),
                    filled: true,
                    fillColor: AppColors.inputSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: AppColors.background,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.background,
                            ),
                          )
                        : Text(
                            _txType == 'income'
                                ? 'Save Income'
                                : _txType == 'moved'
                                    ? 'Save Transfer'
                                    : 'Save Spend',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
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
