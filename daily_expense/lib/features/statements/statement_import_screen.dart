import 'dart:typed_data';
import 'dart:ui';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../../core/widgets/ios_kit.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
import '../settings/app_settings.dart';
import 'statement_models.dart';

class StatementImportScreen extends StatefulWidget {
  const StatementImportScreen({super.key, this.isOnboardingPrompt = false});

  final bool isOnboardingPrompt;

  @override
  State<StatementImportScreen> createState() => _StatementImportScreenState();
}

class _StatementImportScreenState extends State<StatementImportScreen> {
  bool _parsing = false;
  bool _saving = false;
  StatementPreview? _preview;
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // =========================================================================
  //  LOGIC (unchanged behaviour)
  // =========================================================================

  Future<void> _pickAndParseFile() async {
    if (_parsing || _saving) return;
    HapticFeedback.lightImpact();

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
    if (!mounted) return;
    setState(() => _parsing = true);

    final progressNotifier = ValueNotifier<StatementScanProgress>(
      const StatementScanProgress(
        label: 'Uploading statement...',
        done: 0,
        total: 0,
        pct: 0,
        found: 0,
        finished: false,
      ),
    );

    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _StatementScanDialog(
        filename: filename,
        progress: progressNotifier,
      ),
    );

    void closeDialog() {
      if (dialogOpen && mounted) {
        dialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    try {
      final result = await ExpenseRepository.instance.previewBankStatement(
        bytes: bytes,
        filename: filename,
        password: password,
        onProgress: (p) {
          if (mounted && dialogOpen) {
            progressNotifier.value = p;
          }
        },
      );
      if (!mounted) return;
      await Future<void>.delayed(const Duration(milliseconds: 260));
      closeDialog();
      HapticFeedback.mediumImpact();
      setState(() {
        _parsing = false;
        _preview = result;
      });
    } on ApiException catch (e) {
      closeDialog();
      if (!mounted) return;
      setState(() => _parsing = false);

      if (e.code == 'PDF_PASSWORD_REQUIRED' ||
          e.code == 'INVALID_PDF_PASSWORD') {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        if (!mounted) return;
        final entered = await showModalBottomSheet<String>(
          context: context,
          backgroundColor: Colors.transparent,
          isScrollControlled: true,
          isDismissible: false,
          enableDrag: false,
          builder: (_) => _PdfPasswordSheet(
            wrongPassword: e.code == 'INVALID_PDF_PASSWORD',
          ),
        );
        if (!mounted || entered == null || entered.isEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 60));
        if (!mounted) return;
        await _uploadForPreview(
          bytes: bytes,
          filename: filename,
          password: entered,
        );
        return;
      }

      AppSnackbar.error(context, e.message);
    } catch (_) {
      closeDialog();
      if (!mounted) return;
      setState(() => _parsing = false);
      AppSnackbar.error(context, 'Could not read statement file.');
    } finally {
      closeDialog();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      progressNotifier.dispose();
    }
  }

  Future<void> _editRowCategory(StatementRowPreview row) async {
    HapticFeedback.selectionClick();
    final categories = ExpenseCategories.allWithOther;
    var picked = row.category;
    var remember = row.rememberCategory;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SheetSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  row.merchant,
                  style: AppText.displayFont(fontSize: 22, letterSpacing: -0.6),
                ),
                const SizedBox(height: 4),
                Text(
                  row.rawNarration,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 18),
                const SectionLabel('Category'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final cat in categories)
                      SoftChip(
                        label: cat.name,
                        icon: cat.icon,
                        color: cat.color,
                        selected: picked == cat.name,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setSheetState(() => picked = cat.name);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Always categorize ${row.merchant} as $picked',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CupertinoSwitch(
                        value: remember,
                        activeTrackColor: AppColors.primaryAccent,
                        onChanged: (v) {
                          HapticFeedback.selectionClick();
                          setSheetState(() => remember = v);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                PrimaryActionButton(
                  label: 'Apply Category',
                  color: AppColors.secondaryAccent,
                  onTap: () => Navigator.pop(ctx, true),
                ),
              ],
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
      final result = await ExpenseRepository.instance.confirmBankStatement(
        chosen,
      );
      if (!mounted) return;
      setState(() => _saving = false);

      HapticFeedback.mediumImpact();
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

  // =========================================================================
  //  UI
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return preview == null
        ? _buildUploadLanding(context)
        : _buildPreviewList(context, preview);
  }

  Widget _buildUploadLanding(BuildContext context) {
    return IosPage(
      title: widget.isOnboardingPrompt ? 'Jumpstart History' : 'Import Statement',
      controller: _scroll,
      onBack: widget.isOnboardingPrompt
          ? null
          : () => Navigator.of(context).maybePop(),
      trailing: widget.isOnboardingPrompt
          ? Pressable(
              scale: 0.93,
              onTap: () => Navigator.pop(context, false),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Text(
                  'Skip',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
            )
          : null,
      children: [
        PastelCard(
          colors: AppColors.mintCardGradient,
          radius: 30,
          padding: const EdgeInsets.all(24),
          margin: const EdgeInsets.only(bottom: 26),
          child: Column(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.textOnPastel.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: _parsing
                    ? const Padding(
                        padding: EdgeInsets.all(18),
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: AppColors.textOnPastel,
                        ),
                      )
                    : const Icon(
                        Icons.upload_file_rounded,
                        color: AppColors.textOnPastel,
                        size: 30,
                      ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.isOnboardingPrompt
                    ? 'See Spending Insights on Day 1'
                    : 'Import Past Expenses',
                textAlign: TextAlign.center,
                style: AppText.displayFont(
                  fontSize: 23,
                  letterSpacing: -0.7,
                  color: AppColors.textOnPastel,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Upload a bank statement (PDF, CSV, or Excel). Every debit is placed on its exact date and auto-categorized.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textOnPastel.withValues(alpha: 0.78),
                  fontSize: 13.5,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 22),
              Pressable(
                onTap: _parsing ? null : _pickAndParseFile,
                child: Container(
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.textOnPastel,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.3),
                        blurRadius: 16,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.folder_open_rounded,
                        color: AppColors.secondaryAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _parsing
                              ? 'Reading & Categorizing...'
                              : 'Choose PDF / CSV / XLSX',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.secondaryAccent,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.isOnboardingPrompt) ...[
                const SizedBox(height: 10),
                TextButton(
                  onPressed:
                      _parsing ? null : () => Navigator.pop(context, false),
                  child: Text(
                    "Skip for now — I'll track live spends",
                    style: TextStyle(
                      color: AppColors.textOnPastel.withValues(alpha: 0.72),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        FloatingCard(
          tint: AppColors.primaryAccent,
          scrollController: _scroll,
          padding: const EdgeInsets.all(20),
          margin: const EdgeInsets.only(bottom: 14),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 17,
                    color: AppColors.primaryAccent,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '100% PRIVATE & IN-MEMORY',
                      style: TextStyle(
                        color: AppColors.primaryAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 16),
              _SecurityGuaranteeRow(
                icon: Icons.delete_sweep_outlined,
                title: 'Original file is never stored',
                body:
                    'Your PDF or Excel sheet is parsed in memory and immediately discarded—nothing stays on our servers.',
              ),
              SizedBox(height: 14),
              _SecurityGuaranteeRow(
                icon: Icons.filter_alt_outlined,
                title: 'Debits only — balances ignored',
                body:
                    'Account numbers and closing balances are skipped. Only expense dates, payees, and amounts are extracted.',
              ),
              SizedBox(height: 14),
              _SecurityGuaranteeRow(
                icon: Icons.fact_check_outlined,
                title: 'Review every row before saving',
                body:
                    'Duplicate UPI spends already caught by notifications are auto-unchecked so nothing doubles up.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewList(BuildContext context, StatementPreview preview) {
    final s = AppSettings.instance;
    final selectedRows = preview.rows.where((r) => r.selected).toList();
    final selectedTotal = selectedRows.fold<double>(
      0,
      (sum, r) => sum + r.amount,
    );

    return IosPage(
      title: 'Review Import',
      controller: _scroll,
      maxWidth: 640,
      onBack: widget.isOnboardingPrompt
          ? () => setState(() => _preview = null)
          : () => Navigator.of(context).maybePop(),
      bottom: FrostedBottomBar(
        maxWidth: 640,
        child: PrimaryActionButton(
          label:
              'Import ${selectedRows.length} Expenses (${s.money(selectedTotal)})',
          loading: _saving,
          color: AppColors.secondaryAccent,
          onTap: selectedRows.isEmpty ? null : _confirmImport,
        ),
      ),
      children: [
        PastelCard(
          colors: AppColors.lavenderCardGradient,
          radius: 24,
          padding: const EdgeInsets.all(16),
          margin: const EdgeInsets.only(bottom: 22),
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
                        color: AppColors.textOnPastel,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  Pressable(
                    scale: 0.92,
                    onTap: _saving ? null : () => setState(() => _preview = null),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.textOnPastel.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Text(
                        'Change file',
                        style: TextStyle(
                          color: AppColors.textOnPastel,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Found ${preview.totalRowsParsed} debits · '
                '${preview.duplicateCount} already tracked (auto-skipped)',
                style: TextStyle(
                  color: AppColors.textOnPastel.withValues(alpha: 0.78),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        for (final row in preview.rows) _buildRowCard(row, s),
      ],
    );
  }

  Widget _buildRowCard(StatementRowPreview row, AppSettings s) {
    final meta = ExpenseCategories.of(row.category);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 220),
        opacity: row.selected ? 1.0 : 0.5,
        child: Pressable(
          scale: 0.985,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => row.selected = !row.selected);
          },
          child: FloatingCard(
            tint: row.isDuplicate ? AppColors.warning : meta.color,
            radius: 22,
            float: false,
            maxTilt: 0.03,
            scrollController: _scroll,
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                _RoundCheck(selected: row.selected),
                const SizedBox(width: 12),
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
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 6),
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
                          Pressable(
                            scale: 0.93,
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
                                  Icon(meta.icon, size: 12, color: meta.color),
                                  const SizedBox(width: 4),
                                  Text(
                                    row.category,
                                    style: TextStyle(
                                      color: meta.color,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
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
                                color:
                                    AppColors.warning.withValues(alpha: 0.15),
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
                  style: AppText.displayFont(
                    fontSize: 15,
                    letterSpacing: -0.3,
                    tabular: true,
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

// ===========================================================================
//  PRIVATE WIDGETS
// ===========================================================================

class _StatementScanDialog extends StatelessWidget {
  const _StatementScanDialog({
    required this.filename,
    required this.progress,
  });

  final String filename;
  final ValueListenable<StatementScanProgress> progress;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: const Color(0xFF1E222B),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.hairline),
        ),
        child: ValueListenableBuilder<StatementScanProgress>(
          valueListenable: progress,
          builder: (context, current, _) {
            final progressValue = current.pct.clamp(0, 100) / 100;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Scanning statement',
                  style: AppText.displayFont(fontSize: 20, letterSpacing: -0.5),
                ),
                const SizedBox(height: 8),
                Text(
                  filename,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  current.label,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: current.finished ? 1 : progressValue.toDouble(),
                    minHeight: 7,
                    backgroundColor: Colors.white12,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppColors.secondaryAccent,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      current.total > 0
                          ? '${current.done} / ${current.total}'
                          : 'Please wait...',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '${current.found} expenses found',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RoundCheck extends StatelessWidget {
  const _RoundCheck({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppColors.secondaryAccent : Colors.transparent,
        border: Border.all(
          color: selected
              ? AppColors.secondaryAccent
              : Colors.white.withValues(alpha: 0.28),
          width: 1.6,
        ),
        boxShadow: [
          if (selected)
            BoxShadow(
              color: AppColors.secondaryAccent.withValues(alpha: 0.4),
              blurRadius: 10,
            ),
        ],
      ),
      child: AnimatedScale(
        scale: selected ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: const Icon(
          Icons.check_rounded,
          size: 16,
          color: AppColors.textOnPastel,
        ),
      ),
    );
  }
}

class _PdfPasswordSheet extends StatefulWidget {
  const _PdfPasswordSheet({required this.wrongPassword});

  final bool wrongPassword;

  @override
  State<_PdfPasswordSheet> createState() => _PdfPasswordSheetState();
}

class _PdfPasswordSheetState extends State<_PdfPasswordSheet> {
  final _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _controller.text.trim();
    if (v.isEmpty) return;
    FocusScope.of(context).unfocus();
    Navigator.pop(context, v);
  }

  void _cancel() {
    FocusScope.of(context).unfocus();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return SheetSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconBadge(
                icon: Icons.lock_outline_rounded,
                color: AppColors.primaryAccent,
                size: 48,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Password-Protected PDF',
                  style: AppText.displayFont(fontSize: 20, letterSpacing: -0.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              widget.wrongPassword
                  ? 'That password did not unlock the PDF. Please check and try again.'
                  : 'Enter the password to unlock this statement (for example, Customer ID or Name + DOB).',
              key: ValueKey(widget.wrongPassword),
              style: TextStyle(
                color: widget.wrongPassword
                    ? AppColors.danger
                    : AppColors.textMuted,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            obscureText: _obscure,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            cursorColor: AppColors.secondaryAccent,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 16),
            decoration: iosInputDecoration(
              hint: 'Enter PDF password',
              error: widget.wrongPassword,
              suffixIcon: IconButton(
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: AppColors.textMuted,
                  size: 20,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Used once in memory to unlock your file and never saved.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Pressable(
                  onTap: _cancel,
                  child: Container(
                    height: 54,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: PrimaryActionButton(
                  label: 'Unlock & Scan',
                  color: AppColors.secondaryAccent,
                  onTap: _submit,
                ),
              ),
            ],
          ),
        ],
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
        IconBadge(icon: icon, color: AppColors.primaryAccent, size: 34),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}