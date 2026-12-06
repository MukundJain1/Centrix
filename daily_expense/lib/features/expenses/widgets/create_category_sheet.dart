import 'package:flutter/cupertino.dart'
    show
        CupertinoActivityIndicator,
        CupertinoAlertDialog,
        CupertinoDialogAction,
        CupertinoSwitch,
        showCupertinoDialog;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/app_snackbar.dart';
import '../../../core/widgets/ios_kit.dart';
import '../../auth/widgets/pin_verify_sheet.dart';
import '../expense.dart';
import '../expense_repository.dart';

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

// ===========================================================================
//  EDITOR
// ===========================================================================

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
      HapticFeedback.mediumImpact();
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
    final previewColor = ExpenseCategories.colorFromHex(_colorHex);
    final previewIcon = ExpenseCategories.iconFromKey(_iconKey);
    final previewName = _nameCtrl.text.trim().isEmpty
        ? 'Category name'
        : _nameCtrl.text.trim();

    return SheetSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live preview card
          FloatingCard(
            tint: previewColor,
            radius: 24,
            float: false,
            maxTilt: 0,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        previewColor.withValues(alpha: 0.38),
                        previewColor.withValues(alpha: 0.14),
                      ],
                    ),
                    border:
                        Border.all(color: previewColor.withValues(alpha: 0.5)),
                    boxShadow: [
                      BoxShadow(
                        color: previewColor.withValues(alpha: 0.28),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                  child: Icon(previewIcon, color: previewColor, size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isEditing
                            ? (_isBuiltin
                                ? 'Edit Predefined Category'
                                : 'Edit Custom Category')
                            : 'New Category',
                        style: TextStyle(
                          color: previewColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        previewName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.displayFont(
                          fontSize: 21,
                          letterSpacing: -0.5,
                          color: _nameCtrl.text.trim().isEmpty
                              ? AppColors.textMuted
                              : AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _countsAsExpense
                            ? 'Counts as expense'
                            : 'Excluded from spend totals',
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
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameCtrl,
            enabled: !_isOtherFallback,
            autofocus: !_isEditing,
            maxLength: 28,
            cursorColor: previewColor,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            style: TextStyle(
              color: _isOtherFallback
                  ? AppColors.textMuted
                  : AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
            decoration: iosInputDecoration(
              hint: 'e.g. Mom, Roommates, Office Lunch',
              accent: previewColor,
              hideCounter: true,
              helperText: _isOtherFallback
                  ? '"Other" is the system fallback name, but you can edit its icon & color.'
                  : (_isEditing
                      ? 'Renaming updates all existing transactions in this category.'
                      : null),
            ),
          ),
          const SizedBox(height: 14),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Count as an expense',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.topLeft,
                            children: [...previous, ?current],
                          ),
                          child: Text(
                            _countsAsExpense
                                ? 'Deducts from daily budget & Summary totals'
                                : 'Kept in history, excluded from daily spend',
                            key: ValueKey(_countsAsExpense),
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  CupertinoSwitch(
                    value: _countsAsExpense,
                    activeTrackColor: AppColors.primaryAccent,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() => _countsAsExpense = v);
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const SectionLabel('Icon'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final entry in ExpenseCategories.iconChoices.entries)
                Pressable(
                  scale: 0.88,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _iconKey = entry.key);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _iconKey == entry.key
                          ? previewColor.withValues(alpha: 0.22)
                          : Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _iconKey == entry.key
                            ? previewColor
                            : AppColors.hairline,
                        width: _iconKey == entry.key ? 1.6 : 1,
                      ),
                    ),
                    child: Icon(
                      entry.value,
                      size: 21,
                      color: _iconKey == entry.key
                          ? previewColor
                          : AppColors.textMuted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const SectionLabel('Accent color'),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final hex in ExpenseCategories.colorHexChoices)
                Builder(
                  builder: (_) {
                    final color = ExpenseCategories.colorFromHex(hex);
                    final selected =
                        _colorHex.toUpperCase() == hex.toUpperCase();
                    return Pressable(
                      scale: 0.85,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _colorHex = hex);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutBack,
                        width: selected ? 34 : 28,
                        height: selected ? 34 : 28,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? AppColors.textPrimary
                                : Colors.transparent,
                            width: 2.5,
                          ),
                          boxShadow: [
                            if (selected)
                              BoxShadow(
                                color: color.withValues(alpha: 0.5),
                                blurRadius: 12,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 24),
          PrimaryActionButton(
            label: _isEditing ? 'Save Changes' : 'Create Category',
            loading: _saving,
            color: AppColors.secondaryAccent,
            onTap: _resetting ? null : _submit,
          ),
          if (_isBuiltin && (widget.existing?.isEdited ?? false)) ...[
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: (_saving || _resetting) ? null : _resetToDefault,
              icon: _resetting
                  ? const CupertinoActivityIndicator(radius: 8)
                  : const Icon(
                      Icons.restart_alt_rounded,
                      size: 18,
                      color: AppColors.primaryAccent,
                    ),
              label: Text(
                'Reset to default (${widget.existing!.builtinKey})',
                style: const TextStyle(
                  color: AppColors.primaryAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ===========================================================================
//  MANAGE LIST
// ===========================================================================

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

    final deleteTxns = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('Delete "${cat.name}"?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Would you like to move its existing transactions to "Other" or permanently delete those transactions too?',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Move to Other'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete All'),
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
        HapticFeedback.mediumImpact();
        AppSnackbar.success(context, 'Deleted "${cat.name}".');
      }
    } on ApiException catch (e) {
      if (context.mounted) AppSnackbar.error(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetSurface(
      child: ListenableBuilder(
        listenable: ExpenseRepository.instance,
        builder: (context, _) {
          final customList = ExpenseCategories.custom;
          final builtinList = [
            ...ExpenseCategories.builtIn,
            ExpenseCategories.other,
          ];

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Categories',
                          style: AppText.displayFont(
                            fontSize: 26,
                            letterSpacing: -0.8,
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'Tap any category to customize its look or budget rule.',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Pressable(
                    scale: 0.93,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      showCreateCategorySheet(context);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryAccent,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.secondaryAccent
                                .withValues(alpha: 0.3),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 18,
                            color: AppColors.textOnPastel,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'New',
                            style: TextStyle(
                              color: AppColors.textOnPastel,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (customList.isNotEmpty) ...[
                const SectionLabel(
                  'Custom categories',
                  color: AppColors.secondaryAccent,
                ),
                for (final cat in customList)
                  _CategoryManageTile(
                    cat: cat,
                    onEdit: () =>
                        showCategoryEditorSheet(context, existing: cat),
                    onDelete: () => _deleteCustom(context, cat),
                  ),
                const SizedBox(height: 12),
              ],
              const SectionLabel('Predefined categories'),
              for (final cat in builtinList)
                _CategoryManageTile(
                  cat: cat,
                  onEdit: () => showCategoryEditorSheet(context, existing: cat),
                ),
            ],
          );
        },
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        scale: 0.98,
        onTap: () {
          HapticFeedback.selectionClick();
          onEdit();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.inputSurface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.hairline),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            children: [
              IconBadge(icon: cat.icon, color: cat.color, size: 42, circle: true),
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
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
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
                            : AppColors.tertiaryAccent,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (onDelete != null)
                RoundIconButton(
                  icon: Icons.delete_outline_rounded,
                  color: AppColors.danger,
                  size: 34,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    onDelete!();
                  },
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.textMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}