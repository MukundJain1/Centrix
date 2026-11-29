import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/app_snackbar.dart';
import '../../auth/widgets/pin_verify_sheet.dart';
import '../expense.dart';
import '../expense_repository.dart';

/// Opens a unified editor sheet to either create a new custom category
/// (when [existing] is null) or edit any predefined / custom category.
Future<CategoryMeta?> showCategoryEditorSheet(
  BuildContext context, {
  CategoryMeta? existing,
}) {
  return showModalBottomSheet<CategoryMeta>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _CategoryEditorSheet(existing: existing),
  );
}

Future<CategoryMeta?> showCreateCategorySheet(BuildContext context) {
  return showCategoryEditorSheet(context);
}

Future<void> showManageCategoriesSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const _ManageCategoriesSheet(),
  );
}

class _CategoryEditorSheet extends StatefulWidget {
  const _CategoryEditorSheet({this.existing});

  final CategoryMeta? existing;

  @override
  State<_CategoryEditorSheet> createState() => _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends State<_CategoryEditorSheet> {
  late final TextEditingController _nameCtrl =
      TextEditingController(text: widget.existing?.name ?? '');
  late String _iconKey = widget.existing?.iconKey ?? 'family';
  late String _colorHex =
      widget.existing?.colorHex ?? ExpenseCategories.colorHexChoices.first;
  late bool _countsAsExpense = widget.existing?.countsAsExpense ?? true;

  bool _saving = false;
  bool _resetting = false;

  bool get _isEditing => widget.existing != null;
  bool get _isBuiltin =>
      widget.existing != null && !widget.existing!.isCustom;
  bool get _isOtherFallback => widget.existing?.builtinKey == 'Other';

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      AppSnackbar.warning(context, 'Enter a category name first.');
      return;
    }
    if (_saving || _resetting) return;
    setState(() => _saving = true);

    try {
      CategoryMeta saved;
      final target = widget.existing;
      if (target == null) {
        saved = await ExpenseRepository.instance.createCustomCategory(
          name: name,
          iconKey: _iconKey,
          colorHex: _colorHex,
          countsAsExpense: _countsAsExpense,
        );
      } else if (!target.isCustom && target.builtinKey != null) {
        saved = await ExpenseRepository.instance.editBuiltinCategory(
          target.builtinKey!,
          name: _isOtherFallback ? null : name,
          iconKey: _iconKey,
          colorHex: _colorHex,
          countsAsExpense: _countsAsExpense,
        );
      } else {
        saved = await ExpenseRepository.instance.updateCustomCategory(
          target.id!,
          name: name,
          iconKey: _iconKey,
          colorHex: _colorHex,
          countsAsExpense: _countsAsExpense,
        );
      }

      if (!mounted) return;
      AppSnackbar.success(
        context,
        _isEditing
            ? 'Updated "${saved.name}"!'
            : 'Category "${saved.name}" created!',
      );
      Navigator.pop(context, saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, 'Could not save category.');
    }
  }

  Future<void> _resetToDefault() async {
    final bKey = widget.existing?.builtinKey;
    if (bKey == null || _saving || _resetting) return;
    setState(() => _resetting = true);
    try {
      final reset = await ExpenseRepository.instance.resetBuiltinCategory(bKey);
      if (!mounted) return;
      AppSnackbar.success(context, 'Restored "$bKey" to default.');
      Navigator.pop(context, reset);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _resetting = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _resetting = false);
      AppSnackbar.error(context, 'Could not reset category.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 18.0 : 24.0;
    final previewColor = ExpenseCategories.colorFromHex(_colorHex);
    final previewIcon = ExpenseCategories.iconFromKey(_iconKey);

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
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: previewColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(previewIcon, color: previewColor, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isEditing
                                ? (_isBuiltin
                                    ? 'Edit Predefined Category'
                                    : 'Edit Custom Category')
                                : 'Create Custom Category',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 18.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _isBuiltin
                                ? 'Customize name, icon, color & whether it counts toward spend totals.'
                                : 'Personalize how this category looks and behaves.',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _nameCtrl,
                  enabled: !_isOtherFallback,
                  autofocus: !_isEditing,
                  maxLength: 28,
                  style: TextStyle(
                    color: _isOtherFallback
                        ? AppColors.textMuted
                        : AppColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'e.g. Mom, Roommates, Office Lunch',
                    hintStyle: const TextStyle(color: AppColors.textMuted),
                    counterStyle: const TextStyle(color: AppColors.textMuted),
                    helperText: _isOtherFallback
                        ? '"Other" is the system fallback name, but you can edit its icon, color & expense setting.'
                        : (_isEditing
                            ? 'Renaming automatically updates all existing transactions in this category.'
                            : null),
                    helperMaxLines: 2,
                    helperStyle: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
                    ),
                    filled: true,
                    fillColor: AppColors.inputSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.inputSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    activeThumbColor: AppColors.background,
                    activeTrackColor: AppColors.primaryAccent,
                    title: const Text(
                      'Count as an expense',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      _countsAsExpense
                          ? 'Deducts from your daily budget & adds to Summary spend totals.'
                          : 'Kept in your history, but excluded from daily budget & spend totals.',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                    value: _countsAsExpense,
                    onChanged: (v) => setState(() => _countsAsExpense = v),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'ICON & ACCENT COLOR',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ExpenseCategories.iconChoices.entries.map((entry) {
                    final selected = _iconKey == entry.key;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _iconKey = entry.key),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: selected
                              ? previewColor.withValues(alpha: 0.2)
                              : AppColors.inputSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? previewColor
                                : Colors.white.withValues(alpha: 0.06),
                          ),
                        ),
                        child: Icon(
                          entry.value,
                          size: 20,
                          color: selected ? previewColor : AppColors.textMuted,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: ExpenseCategories.colorHexChoices.map((hex) {
                    final color = ExpenseCategories.colorFromHex(hex);
                    final selected =
                        _colorHex.toUpperCase() == hex.toUpperCase();
                    return GestureDetector(
                      onTap: () => setState(() => _colorHex = hex),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? AppColors.textPrimary
                                : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: (_saving || _resetting) ? null : _submit,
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
                            _isEditing ? 'Save Changes' : 'Create Category',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ),
                if (_isBuiltin && (widget.existing?.isEdited ?? false)) ...[
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed:
                        (_saving || _resetting) ? null : _resetToDefault,
                    icon: const Icon(
                      Icons.restart_alt_rounded,
                      size: 18,
                      color: AppColors.secondaryAccent,
                    ),
                    label: Text(
                      'Reset to default (${widget.existing!.builtinKey})',
                      style: const TextStyle(
                        color: AppColors.secondaryAccent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ManageCategoriesSheet extends StatelessWidget {
  const _ManageCategoriesSheet();

  Future<void> _deleteCustom(BuildContext context, CategoryMeta cat) async {
    final id = cat.id;
    if (id == null) return;

    final verified = await showPinVerifySheet(
      context,
      title: 'Verify PIN to Delete Category',
      subtitle: 'Enter your account PIN to delete "${cat.name}".',
    );
    if (!verified || !context.mounted) return;

    final deleteTxns = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.inputSurface,
        title: Text(
          'Delete "${cat.name}"?',
          style: const TextStyle(color: AppColors.textPrimary),
        ),
        content: const Text(
          'Would you like to move its existing transactions to "Other" or permanently delete those transactions too?',
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Move to Other',
              style: TextStyle(color: AppColors.secondaryAccent),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete All',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );

    if (deleteTxns == null || !context.mounted) return;

    try {
      await ExpenseRepository.instance.deleteCustomCategory(
        id,
        deleteTransactions: deleteTxns,
      );
      if (context.mounted) {
        AppSnackbar.success(context, 'Deleted "${cat.name}".');
      }
    } on ApiException catch (e) {
      if (context.mounted) AppSnackbar.error(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: ExpenseRepository.instance,
          builder: (context, _) {
            final customList = ExpenseCategories.custom;
            final builtinList = [
              ...ExpenseCategories.builtIn,
              ExpenseCategories.other,
            ];

            return Column(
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
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Categories',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Tap any predefined or custom category to edit it.',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () => showCreateCategorySheet(context),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('New'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryAccent,
                        foregroundColor: AppColors.background,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      if (customList.isNotEmpty) ...[
                        const Padding(
                          padding: EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            'YOUR CUSTOM CATEGORIES',
                            style: TextStyle(
                              color: AppColors.secondaryAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                        for (final cat in customList) ...[
                          _CategoryManageTile(
                            cat: cat,
                            onEdit: () => showCategoryEditorSheet(
                              context,
                              existing: cat,
                            ),
                            onDelete: () => _deleteCustom(context, cat),
                          ),
                          const SizedBox(height: 8),
                        ],
                        const SizedBox(height: 12),
                      ],
                      const Padding(
                        padding: EdgeInsets.only(left: 4, bottom: 8),
                        child: Text(
                          'PREDEFINED CATEGORIES',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ),
                      for (final cat in builtinList) ...[
                        _CategoryManageTile(
                          cat: cat,
                          onEdit: () => showCategoryEditorSheet(
                            context,
                            existing: cat,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CategoryManageTile extends StatelessWidget {
  const _CategoryManageTile({
    required this.cat,
    required this.onEdit,
    this.onDelete,
  });

  final CategoryMeta cat;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onEdit,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.inputSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.05),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: cat.color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(cat.icon, color: cat.color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      Text(
                        cat.name,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (cat.isEdited)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.secondaryAccent
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Edited',
                            style: TextStyle(
                              color: AppColors.secondaryAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    cat.countsAsExpense
                        ? 'Counts as expense'
                        : 'Excluded from spend totals',
                    style: TextStyle(
                      color: cat.countsAsExpense
                          ? AppColors.primaryAccent
                          : AppColors.warning,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit ${cat.name}',
              onPressed: onEdit,
              icon: const Icon(
                Icons.edit_outlined,
                size: 19,
                color: AppColors.textMuted,
              ),
            ),
            if (onDelete != null)
              IconButton(
                tooltip: 'Delete ${cat.name}',
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: AppColors.danger,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
