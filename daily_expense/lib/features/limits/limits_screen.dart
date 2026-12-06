import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
import '../settings/app_settings.dart';
import '../summary/summary_calc.dart';

class LimitsScreen extends StatefulWidget {
  const LimitsScreen({
    super.key,
    required this.dailyLimit,
    required this.onEditBaseline,
  });

  final double dailyLimit;
  final VoidCallback onEditBaseline;

  @override
  State<LimitsScreen> createState() => _LimitsScreenState();
}

class _LimitsScreenState extends State<LimitsScreen> {
  late int _year = DateTime.now().year;
  late int _month = DateTime.now().month;

  bool _loading = false;
  String _monthLabel = '';
  double? _dailyLimit;
  double? _monthlySurplus;
  double _totalBudgeted = 0;
  double _totalSpentInBudgeted = 0;
  List<Map<String, dynamic>> _budgets = [];
  List<Map<String, dynamic>> _unbudgeted = [];

  @override
  void initState() {
    super.initState();
    _monthLabel = '${SummaryCalc.monthNames[_month - 1]} $_year';
    ExpenseRepository.instance.addListener(_onRepoChanged);
    _loadLimits();
  }

  @override
  void dispose() {
    ExpenseRepository.instance.removeListener(_onRepoChanged);
    super.dispose();
  }

  void _onRepoChanged() {
    _loadLimits();
  }

  Future<void> _loadLimits() async {
    if (_loading) return;
    setState(() => _loading = true);
    final raw = await ExpenseRepository.instance.fetchLimitsOverview(
      year: _year,
      month: _month,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (raw != null) {
        _monthLabel = (raw['month_label'] as String?) ??
            '${SummaryCalc.monthNames[_month - 1]} $_year';
        _dailyLimit = (raw['daily_limit'] as num?)?.toDouble();
        _monthlySurplus = (raw['monthly_surplus'] as num?)?.toDouble();
        _totalBudgeted = (raw['total_budgeted'] as num?)?.toDouble() ?? 0;
        _totalSpentInBudgeted =
            (raw['total_spent_in_budgeted'] as num?)?.toDouble() ?? 0;
        _budgets = ((raw['budgets'] as List<dynamic>?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _unbudgeted = ((raw['unbudgeted_with_spend'] as List<dynamic>?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
    });
  }

  void _stepMonth(int delta) {
    HapticFeedback.selectionClick();
    final next = DateTime(_year, _month + delta, 1);
    setState(() {
      _year = next.year;
      _month = next.month;
    });
    _loadLimits();
  }

  Future<void> _openCapEditor({
    String? initialCategory,
    double? initialLimit,
    int initialAlertPct = 80,
    String? budgetId,
  }) async {
    final expenseCats = ExpenseCategories.allWithOther
        .where((c) => c.countsAsExpense)
        .toList();

    var selectedCat = initialCategory ??
        (expenseCats.isNotEmpty ? expenseCats.first.name : 'Food');
    final limitCtrl = TextEditingController(
      text: initialLimit != null && initialLimit > 0
          ? initialLimit.toStringAsFixed(0)
          : '',
    );
    var alertPct = initialAlertPct;
    var saving = false;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final s = AppSettings.instance;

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
                        children: [
                          Expanded(
                            child: Text(
                              initialCategory != null
                                  ? 'Edit $selectedCat Cap'
                                  : 'Set Category Cap',
                              style: AppText.displayFont(fontSize: 20),
                            ),
                          ),
                          if (budgetId != null)
                            IconButton(
                              tooltip: 'Remove Limit',
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: AppColors.danger,
                              ),
                              onPressed: () async {
                                Navigator.pop(ctx);
                                await ExpenseRepository.instance
                                    .deleteCategoryBudget(budgetId);
                                if (mounted) {
                                  AppSnackbar.success(
                                    context,
                                    'Removed $selectedCat limit.',
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Get alerted when monthly spend crosses your threshold.',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                        ),
                      ),
                      if (initialCategory == null) ...[
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final cat in expenseCats)
                              ChoiceChip(
                                avatar: Icon(
                                  cat.icon,
                                  size: 15,
                                  color: selectedCat == cat.name
                                      ? AppColors.textOnPastel
                                      : cat.color,
                                ),
                                label: Text(cat.name),
                                selected: selectedCat == cat.name,
                                showCheckmark: false,
                                onSelected: (_) =>
                                    setSheetState(() => selectedCat = cat.name),
                                backgroundColor: AppColors.inputSurface,
                                selectedColor: AppColors.secondaryAccent,
                                side: BorderSide.none,
                                labelStyle: TextStyle(
                                  color: selectedCat == cat.name
                                      ? AppColors.textOnPastel
                                      : AppColors.textPrimary,
                                  fontWeight: selectedCat == cat.name
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontSize: 12.5,
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      TextField(
                        controller: limitCtrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: AppText.displayFont(
                          fontSize: 26,
                          color: AppColors.secondaryAccent,
                          tabular: true,
                        ),
                        decoration: InputDecoration(
                          prefixText: '${s.currency} ',
                          prefixStyle: AppText.displayFont(
                            fontSize: 24,
                            color: AppColors.secondaryAccent,
                          ),
                          hintText: '3500',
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
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Alert threshold',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '$alertPct%',
                            style: const TextStyle(
                              color: AppColors.secondaryAccent,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: alertPct.toDouble(),
                        min: 50,
                        max: 100,
                        divisions: 10,
                        activeColor: AppColors.secondaryAccent,
                        onChanged: (v) =>
                            setSheetState(() => alertPct = v.round()),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  final val = double.tryParse(
                                    limitCtrl.text.trim().replaceAll(',', ''),
                                  );
                                  if (val == null || val <= 0) {
                                    AppSnackbar.warning(
                                      context,
                                      'Enter a valid monthly limit.',
                                    );
                                    return;
                                  }
                                  setSheetState(() => saving = true);
                                  try {
                                    await ExpenseRepository.instance
                                        .upsertCategoryBudget(
                                      category: selectedCat,
                                      monthlyLimit: val,
                                      alertPct: alertPct,
                                    );
                                    if (!ctx.mounted) return;
                                    Navigator.pop(ctx);
                                    if (mounted) {
                                      AppSnackbar.success(
                                        context,
                                        'Saved ${s.money(val)}/mo cap for $selectedCat!',
                                      );
                                    }
                                  } on ApiException catch (e) {
                                    setSheetState(() => saving = false);
                                    if (mounted) {
                                      AppSnackbar.error(context, e.message);
                                    }
                                  } catch (_) {
                                    setSheetState(() => saving = false);
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.secondaryAccent,
                            foregroundColor: AppColors.textOnPastel,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            'Save Monthly Cap',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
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
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.instance;
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 360 ? 16.0 : 20.0;
    final effectiveDaily = _dailyLimit ?? widget.dailyLimit;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: RefreshIndicator(
          color: AppColors.secondaryAccent,
          backgroundColor: AppColors.inputSurface,
          onRefresh: _loadLimits,
          child: ListView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 110),
            children: [
              // Liquid Glass Month Switcher
              LiquidGlassBox(
                borderRadius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => _stepMonth(-1),
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        color: AppColors.secondaryAccent,
                      ),
                    ),
                    Text(
                      _monthLabel,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      onPressed: () => _stepMonth(1),
                      icon: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.secondaryAccent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 3D Floating Pastel Iris Mist Guardrail Card
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: AppColors.lavenderCardGradient,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.tertiaryAccent.withValues(alpha: 0.16),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'DAILY SAFE ALLOWANCE',
                          style: TextStyle(
                            color:
                                AppColors.textOnPastel.withValues(alpha: 0.72),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: widget.onEditBaseline,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  AppColors.textOnPastel.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'Edit Baseline',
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
                    const SizedBox(height: 10),
                    Text(
                      '${s.money(effectiveDaily)} / day',
                      style: AppText.displayFont(
                        fontSize: 30,
                        color: AppColors.textOnPastel,
                        letterSpacing: -0.7,
                        tabular: true,
                      ),
                    ),
                    if (_monthlySurplus != null && _monthlySurplus! > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Monthly spendable pool: ${s.money(_monthlySurplus!)}',
                        style: TextStyle(
                          color: AppColors.textOnPastel.withValues(alpha: 0.75),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // Category Monthly Caps Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Category Caps',
                    style: AppText.displayFont(fontSize: 19),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openCapEditor(),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Add Cap'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.secondaryAccent,
                      foregroundColor: AppColors.textOnPastel,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  ),
                ],
              ),
              if (_totalBudgeted > 0) ...[
                const SizedBox(height: 4),
                Text(
                  '${s.money(_totalSpentInBudgeted)} spent of ${s.money(_totalBudgeted)} total capped limits',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12.5,
                  ),
                ),
              ],
              if (_loading) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: AppColors.secondaryAccent,
                  backgroundColor: Colors.transparent,
                ),
              ],
              const SizedBox(height: 12),
              if (_budgets.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.inputSurface,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: const Text(
                    'No category caps yet. Tap "+ Add Cap" to set a monthly ceiling on Food, Shopping, or Entertainment.',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                )
              else
                for (final b in _budgets)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Scroll3dCard(
                      child: _buildBudgetCard(s, b),
                    ),
                  ),
              if (_unbudgeted.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text(
                  'ACTIVE SPEND WITHOUT A CAP',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                for (final u in _unbudgeted)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Scroll3dCard(
                      child: _buildUnbudgetedTile(s, u),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBudgetCard(AppSettings s, Map<String, dynamic> b) {
    final catName = (b['category'] as String?) ?? 'Other';
    final limit = (b['monthly_limit'] as num?)?.toDouble() ?? 0;
    final spent = (b['spent_this_month'] as num?)?.toDouble() ?? 0;
    final usedPct = (b['used_pct'] as num?)?.toInt() ?? 0;
    final alertPct = (b['alert_pct'] as num?)?.toInt() ?? 80;
    final status = (b['status'] as String?) ?? 'ok';
    final budgetId = b['id'] as String?;

    final meta = ExpenseCategories.of(catName);
    final barColor = status == 'exceeded'
        ? AppColors.danger
        : status == 'warning'
            ? AppColors.secondaryAccent
            : AppColors.primaryAccent;

    final ratio = limit > 0 ? (spent / limit).clamp(0.0, 1.0) : 0.0;

    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () => _openCapEditor(
        initialCategory: catName,
        initialLimit: limit,
        initialAlertPct: alertPct,
        budgetId: budgetId,
      ),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF21242E),
              Color(0xFF171920),
            ],
          ),
          border: Border.all(
            color: status == 'ok'
                ? Colors.white.withValues(alpha: 0.08)
                : barColor.withValues(alpha: 0.4),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.36),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: barColor,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    meta.icon,
                    color: AppColors.textOnPastel,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        catName,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${s.money(spent)} of ${s.money(limit)}',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: barColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$usedPct%',
                    style: TextStyle(
                      color: barColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                backgroundColor: AppColors.background,
                valueColor: AlwaysStoppedAnimation<Color>(barColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnbudgetedTile(AppSettings s, Map<String, dynamic> u) {
    final catName = (u['category'] as String?) ?? 'Other';
    final spent = (u['spent_this_month'] as num?)?.toDouble() ?? 0;
    final meta = ExpenseCategories.of(catName);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF21242E),
            Color(0xFF171920),
          ],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: const BoxDecoration(
              color: AppColors.primaryAccent,
              shape: BoxShape.circle,
            ),
            child: Icon(meta.icon, color: AppColors.textOnPastel, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  catName,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                Text(
                  '${s.money(spent)} spent this month',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _openCapEditor(
              initialCategory: catName,
              initialLimit: (spent * 1.2).ceilToDouble(),
            ),
            child: const Text(
              'Set Cap',
              style: TextStyle(
                color: AppColors.secondaryAccent,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
