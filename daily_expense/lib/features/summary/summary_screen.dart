import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  int? _highlightedCategoryIdx;

  // Harmonized Neo-Bank Pastel Chart Palette
  static const List<Color> _chartPastels = [
    Color(0xFFBCE8E4), // Glacier Mint
    Color(0xFFE7F58D), // Volt Cream
    Color(0xFFCBBEE9), // Iris Mist
    Color(0xFFF7C59F), // Soft Apricot
    Color(0xFFA3D5FF), // Sky Frost
    Color(0xFFF4B6C2), // Rose Quartz
  ];

  Color _pastelForIndex(int idx) => _chartPastels[idx % _chartPastels.length];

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
    HapticFeedback.selectionClick();
    setState(() {
      _mode = next;
      _remoteReport = null;
      _highlightedCategoryIdx = null;
    });
    _loadSummary();
  }

  void _changeGranularity(Granularity next) {
    if (_granularity == next) return;
    setState(() {
      _granularity = next;
      _remoteReport = null;
      _highlightedCategoryIdx = null;
    });
    _loadSummary();
  }

  void _stepMonth(int delta) {
    final dt = DateTime(_selectedYear, _selectedMonth + delta, 1);
    setState(() {
      _selectedYear = dt.year;
      _selectedMonth = dt.month;
      _remoteReport = null;
      _highlightedCategoryIdx = null;
    });
    _loadSummary();
  }

  void _stepYear(int delta) {
    setState(() {
      _selectedYear += delta;
      _remoteReport = null;
      _highlightedCategoryIdx = null;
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
        builder: (ctx, setSheetState) => LiquidGlassBox(
          borderRadius: 30,
          color: const Color(0xEC181A22),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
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
                          color: AppColors.secondaryAccent,
                        ),
                      ),
                      Text(
                        '$pickerYear',
                        style: AppText.displayFont(fontSize: 18),
                      ),
                      IconButton(
                        onPressed: () => setSheetState(() => pickerYear++),
                        icon: const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.secondaryAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 12,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 2.1,
                    ),
                    itemBuilder: (ctx, idx) {
                      final m = idx + 1;
                      final key =
                          '$pickerYear-${m.toString().padLeft(2, '0')}';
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
                                ? AppColors.secondaryAccent
                                : AppColors.inputSurface,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            SummaryCalc.monthNames[idx],
                            style: TextStyle(
                              color: isCurrent
                                  ? AppColors.textOnPastel
                                  : hasData
                                      ? AppColors.textPrimary
                                      : AppColors.textMuted,
                              fontWeight: isCurrent || hasData
                                  ? FontWeight.w700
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
        LiquidGlassBox(
          borderRadius: 16,
          padding: const EdgeInsets.all(4),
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
                            ? AppColors.secondaryAccent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: Text(
                          entry.$2,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: _mode == entry.$1
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _mode == entry.$1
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
        const SizedBox(height: 10),
        if (_mode == SummaryRangeMode.recent)
          GranularitySelector(
            value: _granularity,
            onChanged: _changeGranularity,
          )
        else if (_mode == SummaryRangeMode.month)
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
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.calendar_month_outlined,
                          size: 16,
                          color: AppColors.secondaryAccent,
                        ),
                      ],
                    ),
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
          )
        else if (_mode == SummaryRangeMode.year)
          LiquidGlassBox(
            borderRadius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => _stepYear(-1),
                  icon: const Icon(
                    Icons.chevron_left_rounded,
                    color: AppColors.secondaryAccent,
                  ),
                ),
                Text(
                  'Year $_selectedYear',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                IconButton(
                  onPressed: () => _stepYear(1),
                  icon: const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.secondaryAccent,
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
    final donutSize = (width * 0.50).clamp(165.0, 215.0).toDouble();
    final masked = s.hideBalances && !_revealMasked;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: RefreshIndicator(
          color: AppColors.secondaryAccent,
          backgroundColor: AppColors.inputSurface,
          onRefresh: _refresh,
          child: ListView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 110),
            children: [
              _buildTimelineControls(),
              if (_loading && _remoteReport == null) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: AppColors.secondaryAccent,
                  backgroundColor: Colors.transparent,
                ),
              ],
              const SizedBox(height: 16),

              // 1. Pastel Hero Total Spend Card
              _pastelTotalCard(s, report, masked),
              const SizedBox(height: 14),

              // 2. Interactive 3D Isometric Bar Chart Card
              Scroll3dCard(
                child: SummaryCard(
                  title: '3D Spending Trend',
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
                        color: AppColors.secondaryAccent,
                        values: [for (final b in report.buckets) b.amount],
                      ),
                    ],
                    benchmarkValue: report.periodBudget,
                    benchmarkLabel: '${_granularity.label} target',
                    format: (v) => _fmt(s, v),
                    compact: masked ? (_) => '••' : s.compact,
                  ),
                ),
              ),

              // 3. Interactive 3D Beveled Donut + Pastel Category Breakdown
              Scroll3dCard(
                child: SummaryCard(
                  title: 'Category Breakdown',
                  trailing: const Text(
                    'Tap ring or bar',
                    style: TextStyle(
                      color: AppColors.primaryAccent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: report.byCategory.isEmpty
                      ? _empty()
                      : Column(
                          children: [
                            Center(
                              child: DonutChart(
                                size: donutSize,
                                centerTop: '${report.txCount} spends',
                                centerBottom: _fmt(s, report.totalSpent),
                                formatValue: (v) => _fmt(s, v),
                                onSliceSelected: (idx) {
                                  setState(
                                      () => _highlightedCategoryIdx = idx);
                                },
                                slices: [
                                  for (int i = 0;
                                      i < report.byCategory.length;
                                      i++)
                                    DonutSlice(
                                      report.byCategory[i].amount,
                                      _pastelForIndex(i),
                                      label: report.byCategory[i].key,
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            RankedBars(
                              total: report.totalSpent,
                              format: (v) => _fmt(s, v),
                              items: [
                                for (int i = 0;
                                    i < report.byCategory.length;
                                    i++)
                                  RankedItem(
                                    label: report.byCategory[i].key,
                                    subtitle:
                                        '${report.byCategory[i].count} ${report.byCategory[i].count == 1 ? 'spend' : 'spends'} · avg ${_fmt(s, report.byCategory[i].avgAmount)}',
                                    value: report.byCategory[i].amount,
                                    color: (_highlightedCategoryIdx == null ||
                                            _highlightedCategoryIdx == i)
                                        ? _pastelForIndex(i)
                                        : _pastelForIndex(i)
                                            .withValues(alpha: 0.35),
                                    icon: ExpenseCategories.of(
                                            report.byCategory[i].key)
                                        .icon,
                                    onTap: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => CategoryDetailScreen(
                                          category: report.byCategory[i].key,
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
                          ],
                        ),
                ),
              ),

              // 4. Weekday vs Weekend 3D Rhythm Comparison Card
              if (report.weekdayAvg > 0 || report.weekendAvg > 0)
                Scroll3dCard(child: _weekdayVsWeekendCard(s, report)),

              // 5. Baseline Bills & Transfers (Excluded from daily burn)
              if (report.byNonExpenseCategory.isNotEmpty)
                Scroll3dCard(
                  child: SummaryCard(
                    title: 'Baseline Bills & Transfers',
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.tertiaryAccent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Excluded',
                        style: TextStyle(
                          color: AppColors.tertiaryAccent,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_fmt(s, report.nonExpenseTotal)} across ${report.nonExpenseCount} ${report.nonExpenseCount == 1 ? 'payment' : 'payments'} recorded separately from daily spend.',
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
                            for (int i = 0;
                                i < report.byNonExpenseCategory.length;
                                i++)
                              RankedItem(
                                label: report.byNonExpenseCategory[i].key,
                                subtitle:
                                    '${report.byNonExpenseCategory[i].count} ${report.byNonExpenseCategory[i].count == 1 ? 'payment' : 'payments'}',
                                value: report.byNonExpenseCategory[i].amount,
                                color: AppColors.tertiaryAccent,
                                icon: ExpenseCategories.of(
                                        report.byNonExpenseCategory[i].key)
                                    .icon,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CategoryDetailScreen(
                                      category:
                                          report.byNonExpenseCategory[i].key,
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
                      ],
                    ),
                  ),
                ),

              // 6. Top Merchants
              if (report.byMerchant.isNotEmpty)
                Scroll3dCard(
                  child: SummaryCard(
                    title: 'Top Payees',
                    trailing: const Text(
                      'Tap to edit',
                      style: TextStyle(
                        color: AppColors.secondaryAccent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: RankedBars(
                      total: report.totalSpent,
                      format: (v) => _fmt(s, v),
                      items: [
                        for (int i = 0;
                            i < math.min(5, report.byMerchant.length);
                            i++)
                          RankedItem(
                            label: report.byMerchant[i].key,
                            subtitle:
                                '${report.byMerchant[i].count} ${report.byMerchant[i].count == 1 ? 'payment' : 'payments'} · avg ${_fmt(s, report.byMerchant[i].avgAmount)}',
                            value: report.byMerchant[i].amount,
                            color: _pastelForIndex(i),
                            onTap: () => showMerchantRecategorizeSheet(
                              context,
                              merchant: report.byMerchant[i].key,
                              txCount: report.byMerchant[i].count,
                              totalAmount: report.byMerchant[i].amount,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

              // 7. Auto-Capture Sources & Smart Takeaways
              if (report.bySource.isNotEmpty)
                Scroll3dCard(child: _sourceBreakdownCard(s, report)),
              if (report.totalSpent > 0 || report.nonExpenseTotal > 0)
                Scroll3dCard(child: _insightsCard(s, report)),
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

  Widget _pastelTotalCard(AppSettings s, SummaryReport report, bool masked) {
    final last = report.currentBucketSpent;
    final pct = report.changePct;

    String? trendText;
    if (pct != null) {
      final up = pct > 0;
      trendText =
          '${report.currentLabel} ${_fmt(s, last)} · ${up ? '↑' : '↓'} ${pct.abs()}% vs ${report.previousLabel}';
    } else if (_mode == SummaryRangeMode.recent && last > 0) {
      trendText = '${report.currentLabel} ${_fmt(s, last)}';
    }

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.mintCardGradient,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryAccent.withValues(alpha: 0.16),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'TOTAL SPENT · ${report.windowLabel.toUpperCase()}',
                  style: TextStyle(
                    color: AppColors.textOnPastel.withValues(alpha: 0.72),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              if (s.hideBalances)
                GestureDetector(
                  onTap: () => setState(() => _revealMasked = !_revealMasked),
                  child: Icon(
                    masked
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 17,
                    color: AppColors.textOnPastel,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _fmt(s, report.totalSpent),
              style: AppText.displayFont(
                fontSize: 34,
                color: AppColors.textOnPastel,
                letterSpacing: -0.8,
                tabular: true,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Avg ${_fmt(s, report.avgPerBucket)} per ${report.unit} · ${report.txCount} ${report.txCount == 1 ? 'spend' : 'spends'}',
            style: TextStyle(
              color: AppColors.textOnPastel.withValues(alpha: 0.75),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (trendText != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.textOnPastel.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                trendText,
                style: const TextStyle(
                  color: AppColors.textOnPastel,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _weekdayVsWeekendCard(AppSettings s, SummaryReport report) {
    final maxDaily = math.max(report.weekdayAvg, report.weekendAvg);
    final wdRatio = maxDaily > 0 ? (report.weekdayAvg / maxDaily) : 0.0;
    final weRatio = maxDaily > 0 ? (report.weekendAvg / maxDaily) : 0.0;
    final weekendHigher = report.weekendAvg > report.weekdayAvg;

    return SummaryCard(
      title: 'Spending Rhythm',
      trailing: Text(
        weekendHigher ? 'Weekend heavy' : 'Weekday steady',
        style: TextStyle(
          color: weekendHigher
              ? AppColors.secondaryAccent
              : AppColors.primaryAccent,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _rhythmPill(
              label: 'Weekdays (Mon–Fri)',
              amount: '${_fmt(s, report.weekdayAvg)}/day',
              ratio: wdRatio,
              gradient: AppColors.mintCardGradient,
              barColor: AppColors.primaryAccent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _rhythmPill(
              label: 'Weekends (Sat–Sun)',
              amount: '${_fmt(s, report.weekendAvg)}/day',
              ratio: weRatio,
              gradient: AppColors.voltCardGradient,
              barColor: AppColors.secondaryAccent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _rhythmPill({
    required String label,
    required String amount,
    required double ratio,
    required List<Color> gradient,
    required Color barColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              amount,
              style: AppText.displayFont(
                fontSize: 16,
                color: barColor,
                tabular: true,
              ),
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.05, 1.0),
              minHeight: 6,
              backgroundColor: AppColors.elevatedSurface,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sourceBreakdownCard(AppSettings s, SummaryReport report) {
    return SummaryCard(
      title: 'Capture Channels',
      child: Column(
        children: [
          for (final src in report.bySource)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: const BoxDecoration(
                      color: AppColors.primaryAccent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      src.source.contains('upi')
                          ? Icons.notifications_active_outlined
                          : src.source.contains('sms')
                              ? Icons.sms_outlined
                              : Icons.edit_note_rounded,
                      size: 15,
                      color: AppColors.textOnPastel,
                    ),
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
                      fontFeatures: [FontFeature.tabularFigures()],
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
          '${topCat.key} leads your spending at ${topCat.sharePct}% (${_fmt(s, topCat.amount)}).',
        ),
      );
      lines.add(
        _InsightLine(
          Icons.storefront_rounded,
          '${topMerchant.key} is your #1 payee (${_fmt(s, topMerchant.amount)}).',
        ),
      );
      lines.add(
        _InsightLine(
          Icons.bar_chart_rounded,
          'Peak ${report.unit}: ${report.buckets[peakIdx].label} (${_fmt(s, report.buckets[peakIdx].amount)}).',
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

    return SummaryCard(
      title: 'Key Takeaways',
      child: Column(
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(line.icon, size: 18, color: AppColors.secondaryAccent),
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
