import 'package:flutter/material.dart';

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
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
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
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              initialCategory != null
                                  ? 'Edit $selectedCat Limit'
                                  : 'Set Category Monthly Cap',
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                              ),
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
                        'Get alerted automatically when monthly spend crosses your threshold.',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12.5,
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
                                      ? AppColors.background
                                      : cat.color,
                                ),
                                label: Text(cat.name),
                                selected: selectedCat == cat.name,
                                showCheckmark: false,
                                onSelected: (_) =>
                                    setSheetState(() => selectedCat = cat.name),
                                backgroundColor: AppColors.inputSurface,
                                selectedColor: AppColors.primaryAccent,
                                labelStyle: TextStyle(
                                  color: selectedCat == cat.name
                                      ? AppColors.background
                                      : AppColors.textPrimary,
                                  fontWeight: selectedCat == cat.name
                                      ? FontWeight.bold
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
                        style: const TextStyle(
                          color: AppColors.primaryAccent,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: InputDecoration(
                          prefixText: '${s.currency} ',
                          prefixStyle: const TextStyle(
                            color: AppColors.primaryAccent,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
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
                              color: AppColors.warning,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: alertPct.toDouble(),
                        min: 50,
                        max: 100,
                        divisions: 10,
                        activeColor: AppColors.warning,
                        onChanged: (v) =>
                            setSheetState(() => alertPct = v.round()),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 50,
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
                            backgroundColor: AppColors.primaryAccent,
                            foregroundColor: AppColors.background,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            'Save Monthly Cap',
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
          color: AppColors.primaryAccent,
          backgroundColor: AppColors.inputSurface,
          onRefresh: _loadLimits,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
            children: [
              // Month Switcher
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => _stepMonth(-1),
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        color: AppColors.primaryAccent,
                      ),
                    ),
                    Text(
                      _monthLabel,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      onPressed: () => _stepMonth(1),
                      icon: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.primaryAccent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // 1. Macro Baseline Guardrail Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: AppColors.primaryAccent.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'DAILY SAFE ALLOWANCE',
                          style: TextStyle(
                            color: AppColors.primaryAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.3,
                          ),
                        ),
                        TextButton(
                          onPressed: widget.onEditBaseline,
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            'Edit Baseline',
                            style: TextStyle(
                              color: AppColors.secondaryAccent,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${s.money(effectiveDaily)} / day',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (_monthlySurplus != null && _monthlySurplus! > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Monthly spendable pool: ${s.money(_monthlySurplus!)}',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // 2. Category Monthly Caps Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Category Monthly Caps',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openCapEditor(),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Add Cap'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryAccent,
                      foregroundColor: AppColors.background,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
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
                  color: AppColors.primaryAccent,
                  backgroundColor: Colors.transparent,
                ),
              ],
              const SizedBox(height: 12),
              if (_budgets.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.inputSurface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Text(
                    'No category caps yet. Tap "+ Add Cap" to set a monthly ceiling on leaky categories like Food, Shopping, or Entertainment.',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                )
              else
                for (final b in _budgets) _buildBudgetCard(s, b),
              if (_unbudgeted.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text(
                  'Active Spend Without a Cap',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                for (final u in _unbudgeted) _buildUnbudgetedTile(s, u),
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
            ? AppColors.warning
            : AppColors.primaryAccent;

    final ratio = limit > 0 ? (spent / limit).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openCapEditor(
          initialCategory: catName,
          initialLimit: limit,
          initialAlertPct: alertPct,
          budgetId: budgetId,
        ),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.inputSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: status == 'ok'
                  ? Colors.white.withValues(alpha: 0.05)
                  : barColor.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: meta.color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(meta.icon, color: meta.color, size: 19),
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
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${s.money(spent)} of ${s.money(limit)}',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: barColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$usedPct%',
                      style: TextStyle(
                        color: barColor,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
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
      ),
    );
  }

  Widget _buildUnbudgetedTile(AppSettings s, Map<String, dynamic> u) {
    final catName = (u['category'] as String?) ?? 'Other';
    final spent = (u['spent_this_month'] as num?)?.toDouble() ?? 0;
    final meta = ExpenseCategories.of(catName);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.inputSurface.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(meta.icon, color: meta.color, size: 20),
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
                    ),
                  ),
                  Text(
                    '${s.money(spent)} spent this month',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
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
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
