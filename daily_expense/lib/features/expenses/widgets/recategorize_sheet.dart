import 'package:flutter/material.dart';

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
  late String _selectedCategory = widget.expense.category;
  bool _rememberRule = true;
  bool _saving = false;
  bool _deleting = false;

  Future<void> _save() async {
    if (_saving || _deleting) return;
    setState(() => _saving = true);
    try {
      await ExpenseRepository.instance.recategorize(
        widget.expense,
        _selectedCategory,
        rememberRule: _rememberRule,
      );
      if (!mounted) return;
      Navigator.pop(context);
      AppSnackbar.success(
        context,
        _rememberRule
            ? 'Saved! Future payments to ${widget.expense.merchant} will go to $_selectedCategory.'
            : 'Updated category to $_selectedCategory.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, 'Could not update category.');
    }
  }

  Future<void> _confirmDeleteSingle() async {
    if (_saving || _deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.inputSurface,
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
              style: TextStyle(color: AppColors.danger),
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
    final categories = ExpenseCategories.allWithOther;
    final selectedMeta = ExpenseCategories.of(_selectedCategory);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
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
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.expense.merchant,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (widget.expense.payeeVpa != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.expense.payeeVpa!,
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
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
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'CHOOSE CATEGORY',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.3,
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
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...categories.map((cat) {
                    final selected = _selectedCategory == cat.name;
                    return ChoiceChip(
                      avatar: Icon(
                        cat.icon,
                        size: 16,
                        color: selected ? AppColors.background : cat.color,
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
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.w500,
                        fontSize: 13,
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
                      size: 16,
                      color: AppColors.secondaryAccent,
                    ),
                    label: const Text('New Category'),
                    onPressed: _addCustomCategory,
                    backgroundColor: AppColors.inputSurface,
                    side: BorderSide(
                      color: AppColors.secondaryAccent.withValues(alpha: 0.45),
                    ),
                    labelStyle: const TextStyle(
                      color: AppColors.secondaryAccent,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: (selectedMeta.countsAsExpense
                          ? AppColors.primaryAccent
                          : AppColors.warning)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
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
                          : AppColors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        selectedMeta.countsAsExpense
                            ? 'Counts toward your daily budget & Summary spend totals.'
                            : 'Excluded from daily budget & Summary spend totals (kept in your history).',
                        style: TextStyle(
                          color: selectedMeta.countsAsExpense
                              ? AppColors.primaryAccent
                              : AppColors.warning,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  activeThumbColor: AppColors.background,
                  activeTrackColor: AppColors.primaryAccent,
                  title: Text(
                    'Always categorize ${widget.expense.merchant} as $_selectedCategory',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  value: _rememberRule,
                  onChanged: (v) => setState(() => _rememberRule = v),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: (_saving || _deleting) ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryAccent,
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
                      : const Text(
                          'Save Category',
                          style: TextStyle(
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

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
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
              const SizedBox(height: 18),
              Text(
                widget.merchant,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hasFrom
                    ? '${widget.txCount} ${widget.txCount == 1 ? 'payment' : 'payments'} (${s.money(widget.totalAmount)}) currently in ${widget.fromCategory}'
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
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.3,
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
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...categories.map((cat) {
                    final selected = _selectedCategory == cat.name;
                    return ChoiceChip(
                      avatar: Icon(
                        cat.icon,
                        size: 16,
                        color: selected ? AppColors.background : cat.color,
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
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.w500,
                        fontSize: 13,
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
                      size: 16,
                      color: AppColors.secondaryAccent,
                    ),
                    label: const Text('New Category'),
                    onPressed: _addCustomCategory,
                    backgroundColor: AppColors.inputSurface,
                    side: BorderSide(
                      color: AppColors.secondaryAccent.withValues(alpha: 0.45),
                    ),
                    labelStyle: const TextStyle(
                      color: AppColors.secondaryAccent,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: (selectedMeta.countsAsExpense
                          ? AppColors.primaryAccent
                          : AppColors.warning)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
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
                          : AppColors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        selectedMeta.countsAsExpense
                            ? 'Counts toward your daily budget & Summary spend totals.'
                            : 'Excluded from daily budget & Summary spend totals (kept in your history).',
                        style: TextStyle(
                          color: selectedMeta.countsAsExpense
                              ? AppColors.primaryAccent
                              : AppColors.warning,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  activeThumbColor: AppColors.background,
                  activeTrackColor: AppColors.primaryAccent,
                  title: Text(
                    'Always categorize ${widget.merchant} as $_selectedCategory',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  value: _rememberRule,
                  onChanged: (v) => setState(() => _rememberRule = v),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryAccent,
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
                          'Move to $_selectedCategory',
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
    );
  }
}
