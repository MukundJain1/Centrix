import 'package:flutter/material.dart';

import '../../core/theme/colors.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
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
  Granularity _granularity = Granularity.weekly;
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
    final raw = await ExpenseRepository.instance.fetchSummary(_granularity.name);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (raw != null) {
        _remoteReport = SummaryReport.fromJson(raw, _granularity);
        AppSettings.instance.setDailyLimit(_remoteReport?.dailyLimit);
      }
    });
  }

  void _changeGranularity(Granularity next) {
    if (_granularity == next) return;
    setState(() {
      _granularity = next;
      _remoteReport = null;
    });
    _loadSummary();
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
            SummaryCalc.localReport(ExpenseRepository.instance.all, _granularity);
        return _content(context, report);
      },
    );
  }

  String _fmt(AppSettings s, double amount) {
    if (s.hideBalances && !_revealMasked) return '••••';
    return s.money(amount);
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
              GranularitySelector(
                value: _granularity,
                onChanged: _changeGranularity,
              ),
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
                        'Highest first',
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
                                        initialGranularity: _granularity,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Tap any category to see exact merchants, comparison charts & receipts.',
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
                  key: ValueKey('${_granularity.name}-${report.totalSpent}'),
                  labels: [for (final b in report.buckets) b.label],
                  series: [
                    ChartSeries(
                      name: 'Spent',
                      color: AppColors.primaryAccent,
                      values: [for (final b in report.buckets) b.amount],
                    ),
                  ],
                  benchmarkValue: report.periodBudget,
                  benchmarkLabel:
                      '${_granularity.label} target',
                  format: (v) => _fmt(s, v),
                  compact: masked ? (_) => '••' : s.compact,
                ),
              ),
              if (report.byMerchant.isNotEmpty)
                SummaryCard(
                  title: 'Top places you spend',
                  trailing: const Text(
                    'Auto-sorted',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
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
                        ),
                    ],
                  ),
                ),
              if (report.bySource.isNotEmpty) _sourceBreakdownCard(s, report),
              if (report.totalSpent > 0) _insightsCard(s, report),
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
          'No spending in this period yet.',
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
    } else if (last > 0) {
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
            'Average ${_fmt(s, report.avgPerBucket)} per ${report.unit} · ${report.txCount} transactions',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          if (change != null) ...[
            const SizedBox(height: 6),
            change,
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
    var peakIdx = 0;
    for (var i = 1; i < report.buckets.length; i++) {
      if (report.buckets[i].amount > report.buckets[peakIdx].amount) {
        peakIdx = i;
      }
    }

    final topCat = report.byCategory.first;
    final topMerchant = report.byMerchant.first;
    final weekendHigher = report.weekendAvg > report.weekdayAvg * 1.15;

    final lines = <_InsightLine>[
      _InsightLine(
        Icons.pie_chart_rounded,
        '${topCat.key} leads your spending at ${topCat.sharePct}% (${_fmt(s, topCat.amount)} across ${topCat.count} spends).',
      ),
      _InsightLine(
        Icons.storefront_rounded,
        '${topMerchant.key} is your #1 payee (${_fmt(s, topMerchant.amount)}, avg ${_fmt(s, topMerchant.avgAmount)} per payment).',
      ),
      _InsightLine(
        Icons.bar_chart_rounded,
        'Peak ${report.unit}: ${report.buckets[peakIdx].label} with ${_fmt(s, report.buckets[peakIdx].amount)}.',
      ),
      if (report.weekdayAvg > 0 || report.weekendAvg > 0)
        _InsightLine(
          Icons.weekend_outlined,
          weekendHigher
              ? 'Weekend spend averages ${_fmt(s, report.weekendAvg)}/day vs ${_fmt(s, report.weekdayAvg)}/day on weekdays.'
              : 'Weekday spend averages ${_fmt(s, report.weekdayAvg)}/day vs ${_fmt(s, report.weekendAvg)}/day on weekends.',
        ),
    ];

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