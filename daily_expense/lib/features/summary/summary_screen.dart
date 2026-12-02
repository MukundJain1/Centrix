import 'package:flutter/material.dart';

import '../../core/theme/colors.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
import '../expenses/widgets/recategorize_sheet.dart';
import '../settings/app_settings.dart';
import 'category_detail_screen.dart';
import 'summary_calc.dart';
import 'widgets/donut_chart.dart';
import 'widgets/granularity_selector.dart';
import 'widgets/ranked_bars.dart';
import 'widgets/summary_card.dart';
import 'widgets/trend_bar_chart.dart';

class SummaryScreen extends StatefulWidget {
  const SummaryScreen({super.key});

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  SummaryRangeMode _mode = SummaryRangeMode.recent;
  Granularity _granularity = Granularity.weekly;
  late int _selectedYear = DateTime.now().year;
  late int _selectedMonth = DateTime.now().month;

  SummaryReport? _remoteReport;
  bool _loading = false;
  bool _revealMasked = false;

  @override
  void initState() {
    super.initState();
    ExpenseRepository.instance.addListener(_onRepoChanged);
    _refresh();
  }

  @override
  void dispose() {
    ExpenseRepository.instance.removeListener(_onRepoChanged);
    super.dispose();
  }

  void _onRepoChanged() {
    _loadSummary();
  }

  Future<void> _refresh() async {
    await ExpenseRepository.instance.load(force: true);
    await _loadSummary();
  }

  Future<void> _loadSummary() async {
    if (_loading) return;
    setState(() => _loading = true);
    final raw = await ExpenseRepository.instance.fetchSummary(
      mode: _mode.name,
      granularity: _granularity.name,
      year: _selectedYear,
      month: _selectedMonth,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (raw != null) {
        _remoteReport = SummaryReport.fromJson(raw, _granularity);
        AppSettings.instance.setDailyLimit(_remoteReport?.dailyLimit);
      }
    });
  }

  void _changeMode(SummaryRangeMode next) {
    if (_mode == next) return;
    setState(() {
      _mode = next;
      _remoteReport = null;
    });
    _loadSummary();
  }

  void _changeGranularity(Granularity next) {
    if (_granularity == next) return;
    setState(() {
      _granularity = next;
      _remoteReport = null;
    });
    _loadSummary();
  }

  void _stepMonth(int delta) {
    final dt = DateTime(_selectedYear, _selectedMonth + delta, 1);
    setState(() {
      _selectedYear = dt.year;
      _selectedMonth = dt.month;
      _remoteReport = null;
    });
    _loadSummary();
  }

  void _stepYear(int delta) {
    setState(() {
      _selectedYear += delta;
      _remoteReport = null;
    });
    _loadSummary();
  }

  Future<void> _pickMonthYearSheet() async {
    final all = ExpenseRepository.instance.all;
    final activeMonths = <String>{
      for (final e in all)
        '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}',
    };
    var pickerYear = _selectedYear;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
          decoration: const BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.sheetHandle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => setSheetState(() => pickerYear--),
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        color: AppColors.primaryAccent,
                      ),
                    ),
                    Text(
                      '$pickerYear',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      onPressed: () => setSheetState(() => pickerYear++),
                      icon: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.primaryAccent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: 12,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.1,
                  ),
                  itemBuilder: (ctx, idx) {
                    final m = idx + 1;
                    final key = '$pickerYear-${m.toString().padLeft(2, '0')}';
                    final hasData = activeMonths.contains(key);
                    final isCurrent =
                        pickerYear == _selectedYear && m == _selectedMonth;

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.pop(ctx);
                        setState(() {
                          _selectedYear = pickerYear;
                          _selectedMonth = m;
                          _remoteReport = null;
                        });
                        _loadSummary();
                      },
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? AppColors.primaryAccent
                              : AppColors.inputSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: hasData
                                ? AppColors.primaryAccent.withValues(alpha: 0.5)
                                : Colors.white.withValues(alpha: 0.05),
                          ),
                        ),
                        child: Text(
                          SummaryCalc.monthNames[idx],
                          style: TextStyle(
                            color: isCurrent
                                ? AppColors.background
                                : hasData
                                    ? AppColors.textPrimary
                                    : AppColors.textMuted,
                            fontWeight: isCurrent || hasData
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        ExpenseRepository.instance,
        AppSettings.instance,
      ]),
      builder: (context, _) {
        final report = _remoteReport ??
            SummaryCalc.localReport(
              ExpenseRepository.instance.all,
              mode: _mode,
              g: _granularity,
              year: _selectedYear,
              month: _selectedMonth,
            );
        return _content(context, report);
      },
    );
  }

  String _fmt(AppSettings s, double amount) {
    if (s.hideBalances && !_revealMasked) return '••••';
    return s.money(amount);
  }

  Widget _buildTimelineControls() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.inputSurface,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              for (final entry in const [
                (SummaryRangeMode.recent, 'Recent'),
                (SummaryRangeMode.month, 'Month'),
                (SummaryRangeMode.year, 'Year'),
                (SummaryRangeMode.all, 'All Time'),
              ])
                Expanded(
                  child: GestureDetector(
                    onTap: () => _changeMode(entry.$1),
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _mode == entry.$1
                            ? AppColors.secondaryAccent.withValues(alpha: 0.16)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _mode == entry.$1
                              ? AppColors.secondaryAccent
                              : Colors.transparent,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          entry.$2,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _mode == entry.$1
                                ? AppColors.secondaryAccent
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
        const SizedBox(height: 10),
        if (_mode == SummaryRangeMode.recent)
          GranularitySelector(
            value: _granularity,
            onChanged: _changeGranularity,
          )
        else if (_mode == SummaryRangeMode.month)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.inputSurface,
              borderRadius: BorderRadius.circular(18),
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
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickMonthYearSheet,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${SummaryCalc.monthNames[_selectedMonth - 1]} $_selectedYear',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.calendar_month_outlined,
                          size: 16,
                          color: AppColors.primaryAccent,
                        ),
                      ],
                    ),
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
          )
        else if (_mode == SummaryRangeMode.year)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.inputSurface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => _stepYear(-1),
                  icon: const Icon(
                    Icons.chevron_left_rounded,
                    color: AppColors.primaryAccent,
                  ),
                ),
                Text(
                  'Year $_selectedYear',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  onPressed: () => _stepYear(1),
                  icon: const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.primaryAccent,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _content(BuildContext context, SummaryReport report) {
    final s = AppSettings.instance;
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 360 ? 16.0 : 20.0;
    final donutSize = (width * 0.5).clamp(150.0, 210.0).toDouble();
    final masked = s.hideBalances && !_revealMasked;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: RefreshIndicator(
          color: AppColors.primaryAccent,
          backgroundColor: AppColors.inputSurface,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 32),
            children: [
              _buildTimelineControls(),
              if (_loading && _remoteReport == null) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: AppColors.primaryAccent,
                  backgroundColor: Colors.transparent,
                ),
              ],
              const SizedBox(height: 16),
              _totalCard(s, report, masked),
              SummaryCard(
                title: 'Where your money goes',
                trailing: report.byCategory.isNotEmpty
                    ? const Text(
                        'Personal expenses',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11.5,
                        ),
                      )
                    : null,
                child: report.byCategory.isEmpty
                    ? _empty()
                    : Column(
                        children: [
                          Center(
                            child: DonutChart(
                              size: donutSize,
                              centerTop: '${report.txCount} spends',
                              centerBottom: _fmt(s, report.totalSpent),
                              slices: [
                                for (final c in report.byCategory)
                                  DonutSlice(
                                    c.amount,
                                    ExpenseCategories.of(c.key).color,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          RankedBars(
                            total: report.totalSpent,
                            format: (v) => _fmt(s, v),
                            items: [
                              for (final c in report.byCategory)
                                RankedItem(
                                  label: c.key,
                                  subtitle:
                                      '${c.count} ${c.count == 1 ? 'spend' : 'spends'} · avg ${_fmt(s, c.avgAmount)}',
                                  value: c.amount,
                                  color: ExpenseCategories.of(c.key).color,
                                  icon: ExpenseCategories.of(c.key).icon,
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => CategoryDetailScreen(
                                        category: c.key,
                                        initialMode: _mode,
                                        initialGranularity: _granularity,
                                        initialYear: _selectedYear,
                                        initialMonth: _selectedMonth,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Tap any category to see who you paid & change categories.',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
              ),
              if (report.byNonExpenseCategory.isNotEmpty)
                SummaryCard(
                  title: 'Baseline Bills & Transfers',
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Excluded from daily spend',
                      style: TextStyle(
                        color: AppColors.warning,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_fmt(s, report.nonExpenseTotal)} across ${report.nonExpenseCount} ${report.nonExpenseCount == 1 ? 'payment' : 'payments'} (fixed Baseline bills & transfers) — recorded without inflating your daily budget burn.',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12.5,
                          height: 1.38,
                        ),
                      ),
                      const SizedBox(height: 12),
                      RankedBars(
                        total: report.nonExpenseTotal,
                        format: (v) => _fmt(s, v),
                        items: [
                          for (final c in report.byNonExpenseCategory)
                            RankedItem(
                              label: c.key,
                              subtitle:
                                  '${c.count} ${c.count == 1 ? 'payment' : 'payments'} · avg ${_fmt(s, c.avgAmount)}',
                              value: c.amount,
                              color: ExpenseCategories.of(c.key).color,
                              icon: ExpenseCategories.of(c.key).icon,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => CategoryDetailScreen(
                                    category: c.key,
                                    initialMode: _mode,
                                    initialGranularity: _granularity,
                                    initialYear: _selectedYear,
                                    initialMonth: _selectedMonth,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Tap any category above to inspect recipients, trends & receipts.',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              SummaryCard(
                title: 'Spending trend',
                trailing: Text(
                  report.windowLabel,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
                child: TrendBarChart(
                  key: ValueKey(
                      '${_mode.name}-${_granularity.name}-$_selectedYear-$_selectedMonth-${report.totalSpent}'),
                  labels: [for (final b in report.buckets) b.label],
                  series: [
                    ChartSeries(
                      name: 'Spent',
                      color: AppColors.primaryAccent,
                      values: [for (final b in report.buckets) b.amount],
                    ),
                  ],
                  benchmarkValue: report.periodBudget,
                  benchmarkLabel: '${_granularity.label} target',
                  format: (v) => _fmt(s, v),
                  compact: masked ? (_) => '••' : s.compact,
                ),
              ),
              if (report.byMerchant.isNotEmpty)
                SummaryCard(
                  title: 'Top places you spend',
                  trailing: const Text(
                    'Tap to change category',
                    style: TextStyle(
                      color: AppColors.primaryAccent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: RankedBars(
                    total: report.totalSpent,
                    format: (v) => _fmt(s, v),
                    items: [
                      for (final m in report.byMerchant.take(5))
                        RankedItem(
                          label: m.key,
                          subtitle:
                              '${m.count} ${m.count == 1 ? 'payment' : 'payments'} · avg ${_fmt(s, m.avgAmount)}',
                          value: m.amount,
                          color: AppColors.secondaryAccent,
                          onTap: () => showMerchantRecategorizeSheet(
                            context,
                            merchant: m.key,
                            txCount: m.count,
                            totalAmount: m.amount,
                          ),
                        ),
                    ],
                  ),
                ),
              if (report.byNonExpenseMerchant.isNotEmpty)
                SummaryCard(
                  title: 'Top Baseline bills & recipients',
                  trailing: const Text(
                    'Tap to recategorize',
                    style: TextStyle(
                      color: AppColors.warning,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: RankedBars(
                    total: report.nonExpenseTotal,
                    format: (v) => _fmt(s, v),
                    items: [
                      for (final m in report.byNonExpenseMerchant.take(5))
                        RankedItem(
                          label: m.key,
                          subtitle:
                              '${m.count} ${m.count == 1 ? 'payment' : 'payments'} · avg ${_fmt(s, m.avgAmount)}',
                          value: m.amount,
                          color: AppColors.warning,
                          onTap: () => showMerchantRecategorizeSheet(
                            context,
                            merchant: m.key,
                            txCount: m.count,
                            totalAmount: m.amount,
                          ),
                        ),
                    ],
                  ),
                ),
              if (report.bySource.isNotEmpty) _sourceBreakdownCard(s, report),
              if (report.totalSpent > 0 || report.nonExpenseTotal > 0)
                _insightsCard(s, report),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text(
          'No personal expenses in this period yet.',
          style: TextStyle(color: AppColors.textMuted),
        ),
      ),
    );
  }

  Widget _totalCard(AppSettings s, SummaryReport report, bool masked) {
    final last = report.currentBucketSpent;
    final pct = report.changePct;

    Widget? change;
    if (pct != null) {
      final up = pct > 0;
      change = Text(
        '${report.currentLabel} ${_fmt(s, last)} · '
        '${up ? '↑' : '↓'} ${pct.abs()}% vs ${report.previousLabel}',
        style: TextStyle(
          color: up ? AppColors.danger : AppColors.success,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      );
    } else if (_mode == SummaryRangeMode.recent && last > 0) {
      change = Text(
        '${report.currentLabel} ${_fmt(s, last)}',
        style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      );
    }

    final target = report.periodBudget;
    final overTarget = target != null && target > 0 && last > target;

    return SummaryCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total spent · ${report.windowLabel}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                  ),
                ),
              ),
              if (s.hideBalances)
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => setState(() => _revealMasked = !_revealMasked),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      masked
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _fmt(s, report.totalSpent),
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 34,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Average ${_fmt(s, report.avgPerBucket)} per ${report.unit} · ${report.txCount} personal ${report.txCount == 1 ? 'spend' : 'spends'}',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          if (change != null) ...[
            const SizedBox(height: 6),
            change,
          ],
          if (report.nonExpenseTotal > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.background.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.swap_horiz_rounded,
                    size: 16,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Plus ${_fmt(s, report.nonExpenseTotal)} in Baseline bills & transfers · Total outflow ${_fmt(s, report.totalOutflow)}',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (target != null && target > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: (overTarget ? AppColors.danger : AppColors.success)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: (overTarget ? AppColors.danger : AppColors.success)
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    overTarget
                        ? Icons.warning_amber_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 16,
                    color: overTarget ? AppColors.danger : AppColors.success,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      overTarget
                          ? '${report.currentLabel} exceeded your ${_fmt(s, target)} ${report.unit} budget by ${_fmt(s, last - target)}'
                          : '${report.currentLabel} is within your ${_fmt(s, target)} ${report.unit} budget (${_fmt(s, target - last)} left)',
                      style: TextStyle(
                        color:
                            overTarget ? AppColors.danger : AppColors.success,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sourceBreakdownCard(AppSettings s, SummaryReport report) {
    return SummaryCard(
      title: 'How expenses were captured',
      child: Column(
        children: [
          for (final src in report.bySource)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    src.source.contains('upi')
                        ? Icons.notifications_active_outlined
                        : src.source.contains('sms')
                            ? Icons.sms_outlined
                            : Icons.edit_note_rounded,
                    size: 18,
                    color: AppColors.primaryAccent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${src.label} (${src.count})',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    '${_fmt(s, src.amount)} · ${src.sharePct}%',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _insightsCard(AppSettings s, SummaryReport report) {
    final lines = <_InsightLine>[];

    if (report.byCategory.isNotEmpty) {
      var peakIdx = 0;
      for (var i = 1; i < report.buckets.length; i++) {
        if (report.buckets[i].amount > report.buckets[peakIdx].amount) {
          peakIdx = i;
        }
      }

      final topCat = report.byCategory.first;
      final topMerchant = report.byMerchant.first;
      final weekendHigher = report.weekendAvg > report.weekdayAvg * 1.15;

      lines.add(
        _InsightLine(
          Icons.pie_chart_rounded,
          '${topCat.key} leads your spending at ${topCat.sharePct}% (${_fmt(s, topCat.amount)} across ${topCat.count} spends).',
        ),
      );
      lines.add(
        _InsightLine(
          Icons.storefront_rounded,
          '${topMerchant.key} is your #1 payee (${_fmt(s, topMerchant.amount)}, avg ${_fmt(s, topMerchant.avgAmount)} per payment).',
        ),
      );
      lines.add(
        _InsightLine(
          Icons.bar_chart_rounded,
          'Peak ${report.unit}: ${report.buckets[peakIdx].label} with ${_fmt(s, report.buckets[peakIdx].amount)}.',
        ),
      );
      if (report.weekdayAvg > 0 || report.weekendAvg > 0) {
        lines.add(
          _InsightLine(
            Icons.weekend_outlined,
            weekendHigher
                ? 'Weekend spend averages ${_fmt(s, report.weekendAvg)}/day vs ${_fmt(s, report.weekdayAvg)}/day on weekdays.'
                : 'Weekday spend averages ${_fmt(s, report.weekdayAvg)}/day vs ${_fmt(s, report.weekendAvg)}/day on weekends.',
          ),
        );
      }
    }

    if (report.byNonExpenseCategory.isNotEmpty) {
      final topTransferCat = report.byNonExpenseCategory.first;
      lines.add(
        _InsightLine(
          Icons.swap_horiz_rounded,
          '${topTransferCat.key} accounts for ${_fmt(s, topTransferCat.amount)} (${topTransferCat.sharePct}% of your Baseline bills & transfers).',
        ),
      );
    }

    return SummaryCard(
      title: 'Smart insights',
      child: Column(
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(line.icon, size: 18, color: AppColors.primaryAccent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      line.text,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _InsightLine {
  const _InsightLine(this.icon, this.text);

  final IconData icon;
  final String text;
}
