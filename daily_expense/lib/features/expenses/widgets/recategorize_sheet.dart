import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/app_snackbar.dart';
import '../expense.dart';
import '../expense_repository.dart';

Future<void> showRecategorizeSheet(BuildContext context, Expense expense) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _RecategorizeSheet(expense: expense),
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

  Future<void> _save() async {
    if (_saving) return;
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

  @override
  Widget build(BuildContext context) {
    final categories = [...ExpenseCategories.all, ExpenseCategories.other];

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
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
            const SizedBox(height: 18),
            const Text(
              'CHOOSE CATEGORY',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.3,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: categories.map((cat) {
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
              }).toList(),
            ),
            const SizedBox(height: 18),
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
            const SizedBox(height: 20),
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
    );
  }
}