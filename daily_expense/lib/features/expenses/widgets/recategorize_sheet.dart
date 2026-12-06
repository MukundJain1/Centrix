import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoSwitch;
import '../../../core/network/api_exception.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/app_snackbar.dart';
import '../../settings/app_settings.dart';
import '../expense.dart';
import '../expense_repository.dart';
import 'create_category_sheet.dart';

Future<void> showRecategorizeSheet(BuildContext context, Expense expense) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _RecategorizeSheet(expense: expense),
  );
}

Future<void> showMerchantRecategorizeSheet(
  BuildContext context, {
  required String merchant,
  String? fromCategory,
  required int txCount,
  required double totalAmount,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _MerchantRecategorizeSheet(
      merchant: merchant,
      fromCategory: fromCategory,
      txCount: txCount,
      totalAmount: totalAmount,
    ),
  );
}

class _RecategorizeSheet extends StatefulWidget {
  const _RecategorizeSheet({required this.expense});

  final Expense expense;

  @override
  State<_RecategorizeSheet> createState() => _RecategorizeSheetState();
}

class _RecategorizeSheetState extends State<_RecategorizeSheet> {
  late String _txType = widget.expense.txType;
  late String _paymentMode = widget.expense.paymentMode;
  late String _selectedCategory = widget.expense.category;
  late bool _isFixedBill = widget.expense.isFixedBill;
  late int _spreadMonths =
      widget.expense.spreadMonths > 1 ? widget.expense.spreadMonths : 1;
  bool _rememberRule = true;
  bool _saving = false;
  bool _deleting = false;

  static const _incomeSources = [
    'Payback & Family',
    'Salary',
    'Refund',
    'Cashback & Interest',
  ];

  void _switchType(String next) {
    if (_txType == next) return;
    HapticFeedback.selectionClick();
    setState(() {
      _txType = next;
      if (next == 'income') {
        if (!_incomeSources.contains(_selectedCategory)) {
          _selectedCategory = 'Payback & Family';
        }
        _isFixedBill = false;
        _spreadMonths = 1;
      } else if (next == 'moved') {
        _selectedCategory = 'Friends & Family';
        _isFixedBill = false;
        _spreadMonths = 1;
      } else {
        if (_incomeSources.contains(_selectedCategory)) {
          _selectedCategory = 'Other';
        }
      }
    });
  }

  Future<void> _save() async {
    if (_saving || _deleting) return;
    setState(() => _saving = true);
    try {
      await ExpenseRepository.instance.updateTransactionDetails(
        widget.expense,
        category: _selectedCategory,
        txType: _txType,
        paymentMode: _paymentMode,
        isFixedBill: _txType == 'expense' ? _isFixedBill : false,
        spreadMonths: _txType == 'expense' ? _spreadMonths : 1,
        rememberRule: _txType == 'expense' ? _rememberRule : false,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pop(context);
      AppSnackbar.success(context, 'Updated ${widget.expense.merchant}!');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, 'Could not update transaction.');
    }
  }

  Future<void> _confirmDeleteSingle() async {
    if (_saving || _deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.inputSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Delete this transaction?',
          style: TextStyle(color: AppColors.textPrimary),
        ),
        content: Text(
          'Remove ${widget.expense.merchant} from your records? This cannot be undone.',
          style: const TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
              style: TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await ExpenseRepository.instance.deleteTransaction(widget.expense);
      if (!mounted) return;
      Navigator.pop(context);
      AppSnackbar.success(context, 'Transaction deleted.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      AppSnackbar.error(context, 'Could not delete transaction.');
    }
  }

  Future<void> _addCustomCategory() async {
    final created = await showCreateCategorySheet(context);
    if (created != null && mounted) {
      setState(() => _selectedCategory = created.name);
    }
  }

  Future<void> _editSelectedCategory() async {
    final currentMeta = ExpenseCategories.of(_selectedCategory);
    final updated = await showCategoryEditorSheet(
      context,
      existing: currentMeta,
    );
    if (updated != null && mounted) {
      setState(() => _selectedCategory = updated.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.instance;
    final categories = ExpenseCategories.allWithOther;
    final isExpense = _txType == 'expense';
    final isIncome = _txType == 'income';
    final perMonthShare = widget.expense.amount / _spreadMonths;

    return LiquidGlassBox(
      borderRadius: 30,
      color: const Color(0xF0181A22),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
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
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.expense.merchant,
                            style: AppText.displayFont(fontSize: 20),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s.money(widget.expense.amount)}${widget.expense.payeeVpa != null ? ' · ${widget.expense.payeeVpa!}' : ''}',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12.5,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.expense.id != null)
                      IconButton(
                        tooltip: 'Delete Transaction',
                        onPressed: _deleting ? null : _confirmDeleteSingle,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: AppColors.danger,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),

                // 1. Transaction Type (Spend | Income | Moved)
                const Text(
                  'TRANSACTION TYPE',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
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
                            onTap: () => _switchType(item.$1),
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
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: _txType == item.$1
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

                // 2. Payment Mode (UPI | Cash | Card | Bank)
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
                          padding: const EdgeInsets.symmetric(horizontal: 3),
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
                              child: Column(
                                children: [
                                  Icon(
                                    m.$3,
                                    size: 16,
                                    color: _paymentMode == m.$1
                                        ? AppColors.textOnPastel
                                        : AppColors.textMuted,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    m.$2,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: _paymentMode == m.$1
                                          ? AppColors.textOnPastel
                                          : AppColors.textPrimary,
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
                const SizedBox(height: 16),

                // 3. Category or Income Source
                if (isIncome) ...[
                  const Text(
                    'INCOME SOURCE',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final src in _incomeSources)
                        ChoiceChip(
                          label: Text(src),
                          selected: _selectedCategory == src,
                          showCheckmark: false,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = src),
                          backgroundColor: AppColors.inputSurface,
                          selectedColor: AppColors.primaryAccent,
                          side: BorderSide.none,
                          labelStyle: TextStyle(
                            color: _selectedCategory == src
                                ? AppColors.textOnPastel
                                : AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ] else ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'CATEGORY',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _editSelectedCategory,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(
                          Icons.tune_rounded,
                          size: 14,
                          color: AppColors.secondaryAccent,
                        ),
                        label: Text(
                          'Edit "$_selectedCategory"',
                          style: const TextStyle(
                            color: AppColors.secondaryAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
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
                                selected ? AppColors.textOnPastel : cat.color,
                          ),
                          label: Text(cat.name),
                          selected: selected,
                          showCheckmark: false,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat.name),
                          backgroundColor: AppColors.inputSurface,
                          selectedColor: AppColors.secondaryAccent,
                          side: BorderSide.none,
                          labelStyle: TextStyle(
                            color: selected
                                ? AppColors.textOnPastel
                                : AppColors.textPrimary,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            fontSize: 12.5,
                          ),
                        );
                      }),
                      ActionChip(
                        avatar: const Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: AppColors.primaryAccent,
                        ),
                        label: const Text('New Category'),
                        onPressed: _addCustomCategory,
                        backgroundColor: AppColors.inputSurface,
                        side: BorderSide(
                          color: AppColors.primaryAccent.withValues(alpha: 0.4),
                        ),
                        labelStyle: const TextStyle(
                          color: AppColors.primaryAccent,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ],
                if (isExpense) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.inputSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _isFixedBill
                            ? AppColors.tertiaryAccent.withValues(alpha: 0.5)
                            : AppColors.hairline,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Already in Baseline',
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                "Keep in Passbook, exclude from Today's burn",
                                style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        CupertinoSwitch(
                          value: _isFixedBill,
                          activeTrackColor: AppColors.tertiaryAccent,
                          onChanged: (v) => setState(() => _isFixedBill = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    decoration: BoxDecoration(
                      color: AppColors.inputSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _spreadMonths > 1
                            ? AppColors.primaryAccent.withValues(alpha: 0.5)
                            : AppColors.hairline,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Split across months',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              _spreadMonths > 1
                                  ? '${s.money(perMonthShare)}/mo'
                                  : '1 month (full)',
                              style: TextStyle(
                                color: _spreadMonths > 1
                                    ? AppColors.primaryAccent
                                    : AppColors.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final m in const [1, 2, 3, 4, 6, 12])
                              ChoiceChip(
                                label: Text(m == 1 ? '1m' : '${m}m'),
                                selected: _spreadMonths == m,
                                showCheckmark: false,
                                onSelected: (_) =>
                                    setState(() => _spreadMonths = m),
                                backgroundColor: AppColors.background,
                                selectedColor: AppColors.primaryAccent,
                                side: BorderSide.none,
                                labelStyle: TextStyle(
                                  color: _spreadMonths == m
                                      ? AppColors.textOnPastel
                                      : AppColors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.inputSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Remember settings for ${widget.expense.merchant}',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        CupertinoSwitch(
                          value: _rememberRule,
                          activeTrackColor: AppColors.primaryAccent,
                          onChanged: (v) => setState(() => _rememberRule = v),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: (_saving || _deleting) ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.secondaryAccent,
                      foregroundColor: AppColors.textOnPastel,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _saving
                        ? const CupertinoActivityIndicator(
                            radius: 9,
                            color: AppColors.textOnPastel,
                          )
                        : const Text(
                            'Save Changes',
                            style: TextStyle(
                              fontSize: 15,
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

class _MerchantRecategorizeSheet extends StatefulWidget {
  const _MerchantRecategorizeSheet({
    required this.merchant,
    this.fromCategory,
    required this.txCount,
    required this.totalAmount,
  });

  final String merchant;
  final String? fromCategory;
  final int txCount;
  final double totalAmount;

  @override
  State<_MerchantRecategorizeSheet> createState() =>
      _MerchantRecategorizeSheetState();
}

class _MerchantRecategorizeSheetState
    extends State<_MerchantRecategorizeSheet> {
  late String _selectedCategory =
      (widget.fromCategory != null && widget.fromCategory!.isNotEmpty)
          ? widget.fromCategory!
          : 'Other';
  bool _rememberRule = true;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final updatedCount =
          await ExpenseRepository.instance.recategorizeMerchant(
        merchant: widget.merchant,
        fromCategory: widget.fromCategory,
        toCategory: _selectedCategory,
        rememberRule: _rememberRule,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pop(context);
      final label =
          updatedCount == 1 ? '1 payment' : '$updatedCount payments';
      AppSnackbar.success(
        context,
        'Moved $label for ${widget.merchant} to $_selectedCategory!',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, 'Could not update payee category.');
    }
  }

  Future<void> _addCustomCategory() async {
    final created = await showCreateCategorySheet(context);
    if (created != null && mounted) {
      setState(() => _selectedCategory = created.name);
    }
  }

  Future<void> _editSelectedCategory() async {
    final currentMeta = ExpenseCategories.of(_selectedCategory);
    final updated = await showCategoryEditorSheet(
      context,
      existing: currentMeta,
    );
    if (updated != null && mounted) {
      setState(() => _selectedCategory = updated.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.instance;
    final categories = ExpenseCategories.allWithOther;
    final selectedMeta = ExpenseCategories.of(_selectedCategory);
    final hasFrom =
        widget.fromCategory != null && widget.fromCategory!.isNotEmpty;

    return LiquidGlassBox(
      borderRadius: 30,
      color: const Color(0xF0181A22),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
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
                Text(
                  widget.merchant,
                  style: AppText.displayFont(fontSize: 20),
                ),
                const SizedBox(height: 4),
                Text(
                  hasFrom
                      ? '${widget.txCount} ${widget.txCount == 1 ? 'payment' : 'payments'} (${s.money(widget.totalAmount)}) in ${widget.fromCategory}'
                      : '${widget.txCount} ${widget.txCount == 1 ? 'payment' : 'payments'} (${s.money(widget.totalAmount)}) in this period',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'MOVE PAYEE TO CATEGORY',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _editSelectedCategory,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(
                        Icons.tune_rounded,
                        size: 14,
                        color: AppColors.secondaryAccent,
                      ),
                      label: Text(
                        'Edit "$_selectedCategory"',
                        style: const TextStyle(
                          color: AppColors.secondaryAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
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
                          color: selected ? AppColors.textOnPastel : cat.color,
                        ),
                        label: Text(cat.name),
                        selected: selected,
                        showCheckmark: false,
                        onSelected: (_) =>
                            setState(() => _selectedCategory = cat.name),
                        backgroundColor: AppColors.inputSurface,
                        selectedColor: AppColors.secondaryAccent,
                        side: BorderSide.none,
                        labelStyle: TextStyle(
                          color: selected
                              ? AppColors.textOnPastel
                              : AppColors.textPrimary,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          fontSize: 12.5,
                        ),
                      );
                    }),
                    ActionChip(
                      avatar: const Icon(
                        Icons.add_rounded,
                        size: 16,
                        color: AppColors.primaryAccent,
                      ),
                      label: const Text('New Category'),
                      onPressed: _addCustomCategory,
                      backgroundColor: AppColors.inputSurface,
                      side: BorderSide(
                        color: AppColors.primaryAccent.withValues(alpha: 0.4),
                      ),
                      labelStyle: const TextStyle(
                        color: AppColors.primaryAccent,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: (selectedMeta.countsAsExpense
                            ? AppColors.primaryAccent
                            : AppColors.tertiaryAccent)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selectedMeta.countsAsExpense
                            ? Icons.check_circle_outline_rounded
                            : Icons.info_outline_rounded,
                        size: 16,
                        color: selectedMeta.countsAsExpense
                            ? AppColors.primaryAccent
                            : AppColors.tertiaryAccent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          selectedMeta.countsAsExpense
                              ? 'Counts toward your daily budget & Summary spend totals.'
                              : 'Excluded from daily budget & Summary spend totals.',
                          style: TextStyle(
                            color: selectedMeta.countsAsExpense
                                ? AppColors.primaryAccent
                                : AppColors.tertiaryAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.inputSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Always categorize ${widget.merchant} as $_selectedCategory',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CupertinoSwitch(
                        value: _rememberRule,
                        activeTrackColor: AppColors.primaryAccent,
                        onChanged: (v) => setState(() => _rememberRule = v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.secondaryAccent,
                      foregroundColor: AppColors.textOnPastel,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _saving
                        ? const CupertinoActivityIndicator(
                            radius: 9,
                            color: AppColors.textOnPastel,
                          )
                        : Text(
                            'Move to $_selectedCategory',
                            style: const TextStyle(
                              fontSize: 15,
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
