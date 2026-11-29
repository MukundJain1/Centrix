import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
import '../settings/app_settings.dart';
import 'statement_models.dart';

class StatementImportScreen extends StatefulWidget {
  const StatementImportScreen({
    super.key,
    this.isOnboardingPrompt = false,
  });

  final bool isOnboardingPrompt;

  @override
  State<StatementImportScreen> createState() => _StatementImportScreenState();
}

class _StatementImportScreenState extends State<StatementImportScreen> {
  bool _parsing = false;
  bool _saving = false;
  StatementPreview? _preview;

  Future<void> _pickAndParseFile() async {
    if (_parsing || _saving) return;

    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'csv', 'xlsx'],
    );
    if (file == null) return;

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      if (mounted) {
        AppSnackbar.error(context, 'Selected file is empty.');
      }
      return;
    }

    await _uploadForPreview(bytes: bytes, filename: file.name);
  }

  Future<void> _uploadForPreview({
    required Uint8List bytes,
    required String filename,
    String? password,
  }) async {
    setState(() => _parsing = true);
    try {
      final result = await ExpenseRepository.instance.previewBankStatement(
        bytes: bytes,
        filename: filename,
        password: password,
      );
      if (!mounted) return;
      setState(() {
        _parsing = false;
        _preview = result;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _parsing = false);

      if (e.code == 'PDF_PASSWORD_REQUIRED' ||
          e.code == 'INVALID_PDF_PASSWORD') {
        final entered = await _askPdfPassword(
          wrongPassword: e.code == 'INVALID_PDF_PASSWORD',
        );
        if (entered != null && entered.isNotEmpty && mounted) {
          await _uploadForPreview(
            bytes: bytes,
            filename: filename,
            password: entered,
          );
        }
        return;
      }

      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _parsing = false);
      AppSnackbar.error(context, 'Could not read statement file.');
    }
  }

  /// Keyboard-safe, responsive bottom sheet for entering a PDF password.
  Future<String?> _askPdfPassword({bool wrongPassword = false}) async {
    final controller = TextEditingController();
    bool obscure = true;

    final result = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final hPad = MediaQuery.sizeOf(ctx).width < 360 ? 18.0 : 24.0;

          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
              ),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(
                  top: BorderSide(
                    color: AppColors.primaryAccent.withValues(alpha: 0.35),
                    width: 1.2,
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 24),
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
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: AppColors.primaryAccent
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.lock_outline_rounded,
                              color: AppColors.primaryAccent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Password-Protected PDF',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        wrongPassword
                            ? 'That password did not unlock the PDF. Please check and try again.'
                            : 'Enter the password to unlock this statement (for example, your Customer ID or Name + DOB).',
                        style: TextStyle(
                          color: wrongPassword
                              ? AppColors.danger
                              : AppColors.textMuted,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: controller,
                        obscureText: obscure,
                        autofocus: true,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (val) {
                          if (val.trim().isNotEmpty) {
                            Navigator.pop(ctx, val.trim());
                          }
                        },
                        style: const TextStyle(color: AppColors.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Enter PDF password',
                          hintStyle:
                              const TextStyle(color: AppColors.textMuted),
                          filled: true,
                          fillColor: AppColors.inputSurface,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: AppColors.textMuted,
                            ),
                            onPressed: () =>
                                setSheetState(() => obscure = !obscure),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Used once in memory to unlock your file and never saved.',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11.5,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 48,
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(ctx),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.textMuted,
                                  side: BorderSide(
                                    color:
                                        Colors.white.withValues(alpha: 0.14),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: const Text('Cancel'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 48,
                              child: ElevatedButton(
                                onPressed: () {
                                  final v = controller.text.trim();
                                  if (v.isNotEmpty) {
                                    Navigator.pop(ctx, v);
                                  }
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryAccent,
                                  foregroundColor: AppColors.background,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: const Text(
                                  'Unlock & Scan',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    controller.dispose();
    return result;
  }

  Future<void> _editRowCategory(StatementRowPreview row) async {
    final categories = [...ExpenseCategories.all, ExpenseCategories.other];
    var picked = row.category;
    var remember = row.rememberCategory;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final hPad = MediaQuery.sizeOf(ctx).width < 360 ? 18.0 : 24.0;

          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
              ),
              decoration: const BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 24),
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
                      Text(
                        row.merchant,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        row.rawNarration,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final cat in categories)
                            ChoiceChip(
                              avatar: Icon(
                                cat.icon,
                                size: 16,
                                color: picked == cat.name
                                    ? AppColors.background
                                    : cat.color,
                              ),
                              label: Text(cat.name),
                              selected: picked == cat.name,
                              showCheckmark: false,
                              onSelected: (_) =>
                                  setSheetState(() => picked = cat.name),
                              backgroundColor: AppColors.inputSurface,
                              selectedColor: AppColors.primaryAccent,
                              labelStyle: TextStyle(
                                color: picked == cat.name
                                    ? AppColors.background
                                    : AppColors.textPrimary,
                                fontWeight: picked == cat.name
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                fontSize: 13,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.inputSurface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: SwitchListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 14),
                          activeThumbColor: AppColors.background,
                          activeTrackColor: AppColors.primaryAccent,
                          title: Text(
                            'Always categorize ${row.merchant} as $picked',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                            ),
                          ),
                          value: remember,
                          onChanged: (v) => setSheetState(() => remember = v),
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 50,
                        child: ElevatedButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryAccent,
                            foregroundColor: AppColors.background,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            'Apply Category',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    if (saved == true && mounted) {
      setState(() {
        row.category = picked;
        row.rememberCategory = remember;
        if (remember) {
          for (final other in _preview?.rows ?? const <StatementRowPreview>[]) {
            if (other.merchant.toLowerCase() == row.merchant.toLowerCase()) {
              other.category = picked;
              other.rememberCategory = true;
            }
          }
        }
      });
    }
  }

  Future<void> _confirmImport() async {
    final preview = _preview;
    if (preview == null || _saving) return;

    final chosen = preview.rows.where((r) => r.selected).toList();
    if (chosen.isEmpty) {
      AppSnackbar.warning(context, 'Select at least one expense to import.');
      return;
    }

    setState(() => _saving = true);
    try {
      final result =
          await ExpenseRepository.instance.confirmBankStatement(chosen);
      if (!mounted) return;
      setState(() => _saving = false);

      final s = AppSettings.instance;
      AppSnackbar.success(
        context,
        'Imported ${result.importedCount} expenses (${s.money(result.totalImportedAmount)}) under their exact dates!',
      );
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, 'Could not save imported transactions.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: !widget.isOnboardingPrompt,
        iconTheme: const IconThemeData(color: AppColors.primaryAccent),
        title: Text(
          widget.isOnboardingPrompt
              ? 'Jumpstart Your History'
              : 'Import Bank Statement',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          if (widget.isOnboardingPrompt)
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(
                'Skip',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _preview == null
            ? _buildUploadLanding(context)
            : _buildPreviewList(context, _preview!),
      ),
    );
  }

  Widget _buildUploadLanding(BuildContext context) {
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 18.0 : 24.0;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: AppColors.primaryAccent.withValues(alpha: 0.28),
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: AppColors.primaryAccent.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.upload_file_rounded,
                        color: AppColors.primaryAccent,
                        size: 30,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.isOnboardingPrompt
                          ? 'See Your Spending Insights on Day 1'
                          : 'Import Past Expenses Automatically',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Upload a bank statement (PDF, CSV, or Excel). Every debit is placed on its exact date and auto-categorized just like live tracking.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: _parsing ? null : _pickAndParseFile,
                        icon: _parsing
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: AppColors.background,
                                ),
                              )
                            : const Icon(Icons.folder_open_rounded),
                        label: Flexible(
                          child: Text(
                            _parsing
                                ? 'Reading & Categorizing...'
                                : 'Choose Statement (PDF / CSV / XLSX)',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryAccent,
                          foregroundColor: AppColors.background,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                    if (widget.isOnboardingPrompt) ...[
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: _parsing
                            ? null
                            : () => Navigator.pop(context, false),
                        child: const Text(
                          "Skip for now — I'll track live spends",
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 18,
                          color: AppColors.secondaryAccent,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'YOUR DATA IS 100% PRIVATE & SAFE',
                            style: TextStyle(
                              color: AppColors.secondaryAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 14),
                    _SecurityGuaranteeRow(
                      icon: Icons.delete_sweep_outlined,
                      title: 'Original file is never stored',
                      body:
                          'Your PDF/Excel is read in memory to extract debits and immediately discarded—nothing is saved on our servers.',
                    ),
                    SizedBox(height: 12),
                    _SecurityGuaranteeRow(
                      icon: Icons.filter_alt_outlined,
                      title: 'Debits only — balances ignored',
                      body:
                          'Account numbers, closing balances, and salary credits are skipped. Only expense dates, payees, and amounts are extracted.',
                    ),
                    SizedBox(height: 12),
                    _SecurityGuaranteeRow(
                      icon: Icons.fact_check_outlined,
                      title: 'Review every row before saving',
                      body:
                          'Duplicate UPI spends already caught by notifications are auto-unchecked, and you approve every single entry first.',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewList(BuildContext context, StatementPreview preview) {
    final s = AppSettings.instance;
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 14.0 : 18.0;
    final selectedRows = preview.rows.where((r) => r.selected).toList();
    final selectedTotal =
        selectedRows.fold<double>(0, (sum, r) => sum + r.amount);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 10),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            preview.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () => setState(() => _preview = null),
                          child: const Text(
                            'Change file',
                            style: TextStyle(
                              color: AppColors.secondaryAccent,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Found ${preview.totalRowsParsed} debits · '
                      '${preview.duplicateCount} already tracked (auto-skipped)',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Tap any category badge below to adjust it before importing.',
                      style: TextStyle(
                        color: AppColors.primaryAccent,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 16),
                itemCount: preview.rows.length,
                itemBuilder: (context, index) {
                  final row = preview.rows[index];
                  final meta = ExpenseCategories.of(row.category);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.inputSurface.withValues(
                        alpha: row.selected ? 0.85 : 0.35,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: row.isDuplicate
                            ? AppColors.warning.withValues(alpha: 0.3)
                            : Colors.white.withValues(alpha: 0.05),
                      ),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: row.selected,
                          activeColor: AppColors.primaryAccent,
                          checkColor: AppColors.background,
                          onChanged: (v) =>
                              setState(() => row.selected = v ?? false),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.merchant,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    row.occurredDate,
                                    style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => _editRowCategory(row),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: meta.color.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            meta.icon,
                                            size: 12,
                                            color: meta.color,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            row.category,
                                            style: TextStyle(
                                              color: meta.color,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          Icon(
                                            Icons.edit_outlined,
                                            size: 11,
                                            color: meta.color,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (row.isDuplicate)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.warning
                                            .withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'Already logged',
                                        style: TextStyle(
                                          color: AppColors.warning,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          s.money(row.amount),
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 18),
              decoration: BoxDecoration(
                color: AppColors.inputSurface,
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed:
                      (_saving || selectedRows.isEmpty) ? null : _confirmImport,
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
                          'Import ${selectedRows.length} Expenses (${s.money(selectedTotal)})',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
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

class _SecurityGuaranteeRow extends StatelessWidget {
  const _SecurityGuaranteeRow({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.primaryAccent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.38,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
