import 'package:flutter/material.dart';

import '../../core/theme/colors.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
import '../expenses/widgets/recategorize_sheet.dart';
import '../settings/app_settings.dart';
import 'summary_calc.dart';
import 'widgets/granularity_selector.dart';
import 'widgets/ranked_bars.dart';
import 'widgets/summary_card.dart';
import 'widgets/trend_bar_chart.dart';

class CategoryDetailScreen extends StatefulWidget {
  const CategoryDetailScreen({
    super.key,
    required this.category,
    required this.initialGranularity,
  });

  final String category;
  final Granularity initialGranularity;

  @override
  State<CategoryDetailScreen> createState() => _CategoryDetailScreenState();
}

class _CategoryDetailScreenState extends State<CategoryDetailScreen> {
  static const int _maxCompare = 4;
  static const _palette = [
    Color(0xFF4DD0E1),
    Color(0xFFFFB74D),
    Color(0xFFBA68C8),
    Color(0xFF81C784),
  ];

  late Granularity _granularity = widget.initialGranularity;
  final Set<String> _selected = {};
  CategoryReport? _remoteReport;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    ExpenseRepository.instance.addListener(_onRepoChanged);
    _loadCategory();
  }

  @override
  void dispose() {
    ExpenseRepository.instance.removeListener(_onRepoChanged);
    super.dispose();
  }

  void _onRepoChanged() {
    _loadCategory();
  }

  Future<void> _loadCategory() async {
    if (_loading) return;
    setState(() => _loading = true);
    final raw = await ExpenseRepository.instance
        .fetchCategorySummary(widget.category, _granularity.name);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (raw != null) {
        _remoteReport = CategoryReport.fromJson(raw, _granularity);
      }
    });
  }

  void _changeGranularity(Granularity g) {
    if (_granularity == g) return;
    setState(() {
      _granularity = g;
      _remoteReport = null;
      _selected.clear();
    });
    _loadCategory();
  }

  void _toggle(String merchant) {
    setState(() {
      if (_selected.contains(merchant)) {
        _selected.remove(merchant);
      } else if (_selected.length >= _maxCompare) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('You can compare up to 4 at a time.')),
          );
      } else {
        _selected.add(merchant);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = ExpenseCategories.of(widget.category);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: AppColors.primaryAccent),
        title: Row(
          children: [
            Icon(meta.icon, color: meta.color, size: 22),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                widget.category,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([
            ExpenseRepository.instance,
            AppSettings.instance,
          ]),
          builder: (context, _) {
            final report = _remoteReport ??
                SummaryCalc.localCategoryReport(
                  ExpenseRepository.instance.all,
                  widget.category,
                  _granularity,
                );
            return _content(context, meta, report);
          },
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    CategoryMeta meta,
    CategoryReport report,
  ) {
    final s = AppSettings.instance;
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;

    final ranked = report.merchants;
    final names = [for (final m in ranked) m.key];
    Color colorFor(String m) {
      final idx = names.indexOf(m);
      return _palette[(idx < 0 ? 0 : idx) % _palette.length];
    }

    final picked = names.where(_selected.contains).toList();
    final List<ChartSeries> series = picked.isEmpty
        ? [
            ChartSeries(
              name: widget.category,
              color: meta.color,
              values: [for (final b in report.buckets) b.amount],
            ),
          ]
        : [
            for (final m in picked)
              ChartSeries(
                name: m,
                color: colorFor(m),
                values: report.merchantSeries[m] ??
                    List<double>.filled(report.buckets.length, 0),
              ),
          ];

    final chartTitle = picked.isEmpty
        ? '${widget.category} spending trend'
        : picked.length == 1
            ? '${picked.first} spending'
            : 'Comparing ${picked.join(' vs ')}';

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: RefreshIndicator(
          color: AppColors.primaryAccent,
          backgroundColor: AppColors.inputSurface,
          onRefresh: _loadCategory,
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
              SummaryCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Spent on ${widget.category} · ${report.windowLabel}',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        s.money(report.categoryTotal),
                        style: TextStyle(
                          color: meta.color,
                          fontSize: 34,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      report.overallTotal > 0
                          ? '${report.shareOfOverallPct}% of total spending · ${report.txCount} spends (avg ${s.money(report.avgPerTx)})'
                          : 'No spending in this period yet',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (report.categoryTotal > 0)
                SummaryCard(
                  title: 'Where you spend in ${widget.category}',
                  trailing: const Text(
                    'Highest first',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
                  child: RankedBars(
                    total: report.categoryTotal,
                    format: s.money,
                    items: [
                      for (final m in ranked)
                        RankedItem(
                          label: m.key,
                          subtitle:
                              '${m.count} ${m.count == 1 ? 'order' : 'orders'} · avg ${s.money(m.avgAmount)}',
                          value: m.amount,
                          color: colorFor(m.key),
                        ),
                    ],
                  ),
                ),
              if (names.length > 1)
                SummaryCard(
                  title: 'Compare merchants',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _chip(
                            label: 'All',
                            selected: picked.isEmpty,
                            color: meta.color,
                            onTap: () => setState(_selected.clear),
                          ),
                          for (final m in names)
                            _chip(
                              label: m,
                              selected: _selected.contains(m),
                              color: colorFor(m),
                              onTap: () => _toggle(m),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Tap any 2 or more merchants (e.g. Swiggy vs Zomato) for side-by-side bars.',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              SummaryCard(
                title: chartTitle,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrendBarChart(
                      key: ValueKey(
                          '${_granularity.name}-${picked.join(',')}-${report.categoryTotal}'),
                      labels: [for (final b in report.buckets) b.label],
                      series: series,
                      format: s.money,
                      compact: s.compact,
                    ),
                    if (series.length > 1) ...[
                      const SizedBox(height: 16),
                      _comparisonSummary(s, series, report.buckets.length),
                    ],
                  ],
                ),
              ),
              if (report.transactions.isNotEmpty)
                SummaryCard(
                  title: 'Transactions (${report.transactions.length})',
                  trailing: const Text(
                    'Tap to edit',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < report.transactions.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.05),
                          ),
                        _txRow(context, s, report.transactions[i], meta.color),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _txRow(
    BuildContext context,
    AppSettings s,
    Expense tx,
    Color accent,
  ) {
    final d = tx.date;
    final dateStr =
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} · '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showRecategorizeSheet(context, tx),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.receipt_outlined,
                size: 18,
                color: accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tx.merchant,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$dateStr · ${SummaryCalc.sourceLabel(tx.source)}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              s.money(tx.amount),
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      backgroundColor: AppColors.background,
      selectedColor: color.withValues(alpha: 0.2),
      side: BorderSide(
        color: selected ? color : Colors.white.withValues(alpha: 0.1),
      ),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: selected ? color : AppColors.textMuted,
      ),
    );
  }

  Widget _comparisonSummary(
    AppSettings s,
    List<ChartSeries> series,
    int bucketCount,
  ) {
    final totals = [
      for (final x in series) x.values.fold<double>(0, (a, b) => a + b),
    ];

    String? verdict;
    if (series.length == 2) {
      final diff = (totals[0] - totals[1]).abs();
      if (diff == 0) {
        verdict =
            'You spent the same on ${series[0].name} and ${series[1].name}.';
      } else {
        final more = totals[0] > totals[1] ? 0 : 1;
        final less = 1 - more;
        verdict =
            'You spent ${s.money(diff)} more on ${series[more].name} than on ${series[less].name}.';
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < series.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: series[i].color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    series[i].name,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                    ),
                  ),
                ),
                Text(
                  '${s.money(totals[i])}  ·  avg ${s.money(totals[i] / bucketCount)}/${_granularity.unit}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        if (verdict != null) ...[
          const SizedBox(height: 8),
          Text(
            verdict,
            style: const TextStyle(
              color: AppColors.primaryAccent,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}