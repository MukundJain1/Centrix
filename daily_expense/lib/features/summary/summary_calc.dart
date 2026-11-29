import '../expenses/expense.dart';

enum SummaryRangeMode { recent, month, year, all }

enum Granularity {
  daily('Daily', 'day', 'Last 7 days', 'Today', 'yesterday'),
  weekly('Weekly', 'week', 'Last 6 weeks', 'This week', 'last week'),
  monthly('Monthly', 'month', 'Last 6 months', 'This month', 'last month');

  const Granularity(
    this.label,
    this.unit,
    this.windowLabel,
    this.currentLabel,
    this.previousLabel,
  );

  final String label;
  final String unit;
  final String windowLabel;
  final String currentLabel;
  final String previousLabel;
}

class TimeBucket {
  const TimeBucket(this.start, this.end, this.label);

  final DateTime start;
  final DateTime end;
  final String label;
}

class BucketPoint {
  const BucketPoint({
    required this.label,
    required this.amount,
    required this.count,
  });

  final String label;
  final double amount;
  final int count;

  factory BucketPoint.fromJson(Map<String, dynamic> json) => BucketPoint(
        label: (json['label'] as String?) ?? '',
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
}

class RankedSpend {
  const RankedSpend({
    required this.key,
    required this.amount,
    required this.count,
    required this.avgAmount,
    required this.sharePct,
  });

  final String key;
  final double amount;
  final int count;
  final double avgAmount;
  final int sharePct;

  factory RankedSpend.fromJson(Map<String, dynamic> json) => RankedSpend(
        key: (json['key'] as String?) ?? 'Unknown',
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        count: (json['count'] as num?)?.toInt() ?? 0,
        avgAmount: (json['avg_amount'] as num?)?.toDouble() ?? 0,
        sharePct: (json['share_pct'] as num?)?.toInt() ?? 0,
      );
}

class SourceBreakdown {
  const SourceBreakdown({
    required this.source,
    required this.label,
    required this.amount,
    required this.count,
    required this.sharePct,
  });

  final String source;
  final String label;
  final double amount;
  final int count;
  final int sharePct;

  factory SourceBreakdown.fromJson(Map<String, dynamic> json) =>
      SourceBreakdown(
        source: (json['source'] as String?) ?? 'manual',
        label: (json['label'] as String?) ?? 'Manual Entry',
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        count: (json['count'] as num?)?.toInt() ?? 0,
        sharePct: (json['share_pct'] as num?)?.toInt() ?? 0,
      );
}

class SummaryReport {
  const SummaryReport({
    required this.granularity,
    required this.windowLabel,
    required this.unit,
    required this.currentLabel,
    required this.previousLabel,
    required this.totalSpent,
    required this.txCount,
    required this.avgPerBucket,
    required this.currentBucketSpent,
    required this.previousBucketSpent,
    required this.changePct,
    required this.dailyLimit,
    required this.periodBudget,
    required this.weekdayAvg,
    required this.weekendAvg,
    required this.nonExpenseTotal,
    required this.nonExpenseCount,
    required this.totalOutflow,
    required this.buckets,
    required this.byCategory,
    required this.byMerchant,
    required this.byNonExpenseCategory,
    required this.byNonExpenseMerchant,
    required this.bySource,
  });

  final Granularity granularity;
  final String windowLabel;
  final String unit;
  final String currentLabel;
  final String previousLabel;
  final double totalSpent;
  final int txCount;
  final double avgPerBucket;
  final double currentBucketSpent;
  final double previousBucketSpent;
  final int? changePct;
  final double? dailyLimit;
  final double? periodBudget;
  final double weekdayAvg;
  final double weekendAvg;
  final double nonExpenseTotal;
  final int nonExpenseCount;
  final double totalOutflow;
  final List<BucketPoint> buckets;
  final List<RankedSpend> byCategory;
  final List<RankedSpend> byMerchant;
  final List<RankedSpend> byNonExpenseCategory;
  final List<RankedSpend> byNonExpenseMerchant;
  final List<SourceBreakdown> bySource;

  factory SummaryReport.fromJson(
    Map<String, dynamic> json,
    Granularity fallbackGranularity,
  ) {
    final spent = (json['total_spent'] as num?)?.toDouble() ?? 0;
    final nonExp = (json['non_expense_total'] as num?)?.toDouble() ?? 0;
    final outflow =
        (json['total_outflow'] as num?)?.toDouble() ?? (spent + nonExp);

    return SummaryReport(
      granularity: fallbackGranularity,
      windowLabel:
          (json['window_label'] as String?) ?? fallbackGranularity.windowLabel,
      unit: (json['unit'] as String?) ?? fallbackGranularity.unit,
      currentLabel:
          (json['current_label'] as String?) ?? fallbackGranularity.currentLabel,
      previousLabel: (json['previous_label'] as String?) ??
          fallbackGranularity.previousLabel,
      totalSpent: spent,
      txCount: (json['tx_count'] as num?)?.toInt() ?? 0,
      avgPerBucket: (json['avg_per_bucket'] as num?)?.toDouble() ?? 0,
      currentBucketSpent:
          (json['current_bucket_spent'] as num?)?.toDouble() ?? 0,
      previousBucketSpent:
          (json['previous_bucket_spent'] as num?)?.toDouble() ?? 0,
      changePct: (json['change_pct'] as num?)?.toInt(),
      dailyLimit: (json['daily_limit'] as num?)?.toDouble(),
      periodBudget: (json['period_budget'] as num?)?.toDouble(),
      weekdayAvg: (json['weekday_avg'] as num?)?.toDouble() ?? 0,
      weekendAvg: (json['weekend_avg'] as num?)?.toDouble() ?? 0,
      nonExpenseTotal: nonExp,
      nonExpenseCount: (json['non_expense_count'] as num?)?.toInt() ?? 0,
      totalOutflow: outflow,
      buckets: ((json['buckets'] as List<dynamic>?) ?? [])
          .map((e) => BucketPoint.fromJson(e as Map<String, dynamic>))
          .toList(),
      byCategory: ((json['by_category'] as List<dynamic>?) ?? [])
          .map((e) => RankedSpend.fromJson(e as Map<String, dynamic>))
          .toList(),
      byMerchant: ((json['by_merchant'] as List<dynamic>?) ?? [])
          .map((e) => RankedSpend.fromJson(e as Map<String, dynamic>))
          .toList(),
      byNonExpenseCategory:
          ((json['by_non_expense_category'] as List<dynamic>?) ?? [])
              .map((e) => RankedSpend.fromJson(e as Map<String, dynamic>))
              .toList(),
      byNonExpenseMerchant:
          ((json['by_non_expense_merchant'] as List<dynamic>?) ?? [])
              .map((e) => RankedSpend.fromJson(e as Map<String, dynamic>))
              .toList(),
      bySource: ((json['by_source'] as List<dynamic>?) ?? [])
          .map((e) => SourceBreakdown.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class CategoryReport {
  const CategoryReport({
    required this.category,
    required this.countsAsExpense,
    required this.granularity,
    required this.windowLabel,
    required this.unit,
    required this.categoryTotal,
    required this.overallTotal,
    required this.shareOfOverallPct,
    required this.txCount,
    required this.avgPerTx,
    required this.buckets,
    required this.merchants,
    required this.merchantSeries,
    required this.transactions,
  });

  final String category;
  final bool countsAsExpense;
  final Granularity granularity;
  final String windowLabel;
  final String unit;
  final double categoryTotal;
  final double overallTotal;
  final int shareOfOverallPct;
  final int txCount;
  final double avgPerTx;
  final List<BucketPoint> buckets;
  final List<RankedSpend> merchants;
  final Map<String, List<double>> merchantSeries;
  final List<Expense> transactions;

  factory CategoryReport.fromJson(
    Map<String, dynamic> json,
    Granularity fallbackGranularity,
  ) {
    final catName = (json['category'] as String?) ?? 'Other';
    final rawSeries =
        (json['merchant_series'] as Map<String, dynamic>?) ?? const {};
    final parsedSeries = <String, List<double>>{};
    rawSeries.forEach((key, value) {
      parsedSeries[key] = ((value as List<dynamic>?) ?? [])
          .map((n) => (n as num).toDouble())
          .toList();
    });

    return CategoryReport(
      category: catName,
      countsAsExpense: (json['counts_as_expense'] as bool?) ??
          ExpenseCategories.countsAsExpense(catName),
      granularity: fallbackGranularity,
      windowLabel:
          (json['window_label'] as String?) ?? fallbackGranularity.windowLabel,
      unit: (json['unit'] as String?) ?? fallbackGranularity.unit,
      categoryTotal: (json['category_total'] as num?)?.toDouble() ?? 0,
      overallTotal: (json['overall_total'] as num?)?.toDouble() ?? 0,
      shareOfOverallPct:
          (json['share_of_overall_pct'] as num?)?.toInt() ?? 0,
      txCount: (json['tx_count'] as num?)?.toInt() ?? 0,
      avgPerTx: (json['avg_per_tx'] as num?)?.toDouble() ?? 0,
      buckets: ((json['buckets'] as List<dynamic>?) ?? [])
          .map((e) => BucketPoint.fromJson(e as Map<String, dynamic>))
          .toList(),
      merchants: ((json['merchants'] as List<dynamic>?) ?? [])
          .map((e) => RankedSpend.fromJson(e as Map<String, dynamic>))
          .toList(),
      merchantSeries: parsedSeries,
      transactions: ((json['transactions'] as List<dynamic>?) ?? [])
          .map((e) => Expense.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class SummaryCalc {
  SummaryCalc._();

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String sourceLabel(String source) {
    switch (source) {
      case 'upi_notification':
      case 'notification':
        return 'UPI Auto-Capture';
      case 'sms':
        return 'Bank SMS Auto-Read';
      case 'statement':
        return 'Statement Import';
      default:
        return 'Manual Entry';
    }
  }

  static List<TimeBucket> bucketsFor({
    required SummaryRangeMode mode,
    required Granularity g,
    required DateTime now,
    int? year,
    int? month,
    List<Expense> all = const [],
  }) {
    final today = DateTime(now.year, now.month, now.day);

    if (mode == SummaryRangeMode.month) {
      final y = year ?? today.year;
      final m = month ?? today.month;
      final start = DateTime(y, m, 1);
      final end = DateTime(y, m + 1, 1);
      final out = <TimeBucket>[];
      var cursor = start;
      while (cursor.isBefore(end)) {
        final next = cursor.add(const Duration(days: 7));
        final segEnd = next.isAfter(end) ? end : next;
        final lastDay = segEnd.subtract(const Duration(days: 1)).day;
        out.add(TimeBucket(
          cursor,
          segEnd,
          cursor.day == lastDay ? '${cursor.day}' : '${cursor.day}-$lastDay',
        ));
        cursor = segEnd;
      }
      return out;
    }

    if (mode == SummaryRangeMode.year) {
      final y = year ?? today.year;
      return List.generate(12, (i) {
        final start = DateTime(y, i + 1, 1);
        return TimeBucket(start, DateTime(y, i + 2, 1), monthNames[i]);
      });
    }

    if (mode == SummaryRangeMode.all) {
      var earliest = DateTime(today.year, today.month, 1);
      for (final e in all) {
        final d = DateTime(e.date.year, e.date.month, 1);
        if (d.isBefore(earliest)) earliest = d;
      }
      final endAnchor = DateTime(today.year, today.month, 1);
      final out = <TimeBucket>[];
      var cursor = earliest;
      while (!cursor.isAfter(endAnchor)) {
        final nxt = DateTime(cursor.year, cursor.month + 1, 1);
        final yrShort = cursor.year.toString().substring(2);
        out.add(
            TimeBucket(cursor, nxt, "${monthNames[cursor.month - 1]} '$yrShort"));
        cursor = nxt;
      }
      return out.length > 18 ? out.sublist(out.length - 18) : out;
    }

    return buckets(g, now);
  }

  static List<TimeBucket> buckets(Granularity g, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);

    switch (g) {
      case Granularity.daily:
        return List.generate(7, (i) {
          final start = DateTime(today.year, today.month, today.day - (6 - i));
          return TimeBucket(
            start,
            DateTime(start.year, start.month, start.day + 1),
            _weekdays[start.weekday - 1],
          );
        });

      case Granularity.weekly:
        final thisWeek =
            DateTime(today.year, today.month, today.day - (today.weekday - 1));
        return List.generate(6, (i) {
          final start = DateTime(
            thisWeek.year,
            thisWeek.month,
            thisWeek.day - 7 * (5 - i),
          );
          return TimeBucket(
            start,
            DateTime(start.year, start.month, start.day + 7),
            '${start.day} ${monthNames[start.month - 1]}',
          );
        });

      case Granularity.monthly:
        return List.generate(6, (i) {
          final start = DateTime(today.year, today.month - (5 - i), 1);
          return TimeBucket(
            start,
            DateTime(start.year, start.month + 1, 1),
            monthNames[start.month - 1],
          );
        });
    }
  }

  static List<Expense> inWindow(List<Expense> all, List<TimeBucket> buckets) {
    final start = buckets.first.start;
    final end = buckets.last.end;
    return all
        .where((e) => !e.date.isBefore(start) && e.date.isBefore(end))
        .toList();
  }

  static double total(Iterable<Expense> list) =>
      list.fold<double>(0, (sum, e) => sum + e.amount);

  static List<RankedSpend> rankDetailed(
    Iterable<Expense> list,
    String Function(Expense) key,
    double windowTotal,
  ) {
    final totals = <String, double>{};
    final counts = <String, int>{};
    for (final e in list) {
      final k = key(e);
      totals[k] = (totals[k] ?? 0) + e.amount;
      counts[k] = (counts[k] ?? 0) + 1;
    }
    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return [
      for (final entry in entries)
        RankedSpend(
          key: entry.key,
          amount: entry.value,
          count: counts[entry.key] ?? 0,
          avgAmount: (counts[entry.key] ?? 0) > 0
              ? entry.value / counts[entry.key]!
              : 0,
          sharePct:
              windowTotal > 0 ? (entry.value / windowTotal * 100).round() : 0,
        ),
    ];
  }

  static SummaryReport localReport(
    List<Expense> all, {
    SummaryRangeMode mode = SummaryRangeMode.recent,
    Granularity g = Granularity.weekly,
    int? year,
    int? month,
  }) {
    final now = DateTime.now();
    final bList = bucketsFor(
      mode: mode,
      g: g,
      now: now,
      year: year,
      month: month,
      all: all,
    );
    final inWin = inWindow(all, bList);
    final win = inWin
        .where((e) => ExpenseCategories.countsAsExpense(e.category))
        .toList();
    final nonExpWin = inWin
        .where((e) => !ExpenseCategories.countsAsExpense(e.category))
        .toList();

    final winTotal = total(win);
    final nonExpTotal = total(nonExpWin);

    final bAmounts = List<double>.filled(bList.length, 0);
    final bCounts = List<int>.filled(bList.length, 0);
    double weekdayTotal = 0;
    double weekendTotal = 0;

    for (final e in win) {
      if (e.date.weekday >= 6) {
        weekendTotal += e.amount;
      } else {
        weekdayTotal += e.amount;
      }
      for (var i = 0; i < bList.length; i++) {
        if (!e.date.isBefore(bList[i].start) && e.date.isBefore(bList[i].end)) {
          bAmounts[i] += e.amount;
          bCounts[i] += 1;
          break;
        }
      }
    }

    final totalDays =
        bList.last.end.difference(bList.first.start).inDays.clamp(1, 5000);
    var weekendDays = 0;
    for (var d = 0; d < totalDays; d++) {
      if (bList.first.start.add(Duration(days: d)).weekday >= 6) {
        weekendDays++;
      }
    }
    final weekdayDays = (totalDays - weekendDays).clamp(1, 5000);
    weekendDays = weekendDays.clamp(1, 5000);

    final current = bAmounts.last;
    final previous = bAmounts.length >= 2 ? bAmounts[bAmounts.length - 2] : 0.0;
    final changePct = (mode == SummaryRangeMode.recent && previous > 0)
        ? ((current - previous) / previous * 100).round()
        : null;

    final srcRanked = rankDetailed(win, (e) => sourceLabel(e.source), winTotal);

    final winLabel = mode == SummaryRangeMode.month
        ? '${monthNames[(month ?? now.month) - 1]} ${year ?? now.year}'
        : mode == SummaryRangeMode.year
            ? 'Year ${year ?? now.year}'
            : mode == SummaryRangeMode.all
                ? 'All Time'
                : g.windowLabel;

    final unitLabel = mode == SummaryRangeMode.month
        ? 'week'
        : (mode == SummaryRangeMode.year || mode == SummaryRangeMode.all)
            ? 'month'
            : g.unit;

    return SummaryReport(
      granularity: g,
      windowLabel: winLabel,
      unit: unitLabel,
      currentLabel: g.currentLabel,
      previousLabel: g.previousLabel,
      totalSpent: winTotal,
      txCount: win.length,
      avgPerBucket: winTotal / bList.length,
      currentBucketSpent: current,
      previousBucketSpent: previous,
      changePct: changePct,
      dailyLimit: null,
      periodBudget: null,
      weekdayAvg: weekdayTotal / weekdayDays,
      weekendAvg: weekendTotal / weekendDays,
      nonExpenseTotal: nonExpTotal,
      nonExpenseCount: nonExpWin.length,
      totalOutflow: winTotal + nonExpTotal,
      buckets: [
        for (var i = 0; i < bList.length; i++)
          BucketPoint(
            label: bList[i].label,
            amount: bAmounts[i],
            count: bCounts[i],
          ),
      ],
      byCategory: rankDetailed(win, (e) => e.category, winTotal),
      byMerchant: rankDetailed(win, (e) => e.merchant, winTotal),
      byNonExpenseCategory:
          rankDetailed(nonExpWin, (e) => e.category, nonExpTotal),
      byNonExpenseMerchant:
          rankDetailed(nonExpWin, (e) => e.merchant, nonExpTotal),
      bySource: [
        for (final s in srcRanked)
          SourceBreakdown(
            source: s.key.toLowerCase().replaceAll(' ', '_'),
            label: s.key,
            amount: s.amount,
            count: s.count,
            sharePct: s.sharePct,
          ),
      ],
    );
  }

  static CategoryReport localCategoryReport(
    List<Expense> all,
    String category, {
    SummaryRangeMode mode = SummaryRangeMode.recent,
    Granularity g = Granularity.weekly,
    int? year,
    int? month,
  }) {
    final now = DateTime.now();
    final isExpenseCat = ExpenseCategories.countsAsExpense(category);
    final bList = bucketsFor(
      mode: mode,
      g: g,
      now: now,
      year: year,
      month: month,
      all: all,
    );
    final overallWin = inWindow(all, bList);
    final peerTotal = total(
      overallWin.where(
        (e) => ExpenseCategories.countsAsExpense(e.category) == isExpenseCat,
      ),
    );

    final catWin = overallWin.where((e) => e.category == category).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final catTotal = total(catWin);

    final bAmounts = List<double>.filled(bList.length, 0);
    final bCounts = List<int>.filled(bList.length, 0);
    final mSeries = <String, List<double>>{};

    for (final e in catWin) {
      mSeries.putIfAbsent(e.merchant, () => List<double>.filled(bList.length, 0));
      for (var i = 0; i < bList.length; i++) {
        if (!e.date.isBefore(bList[i].start) && e.date.isBefore(bList[i].end)) {
          bAmounts[i] += e.amount;
          bCounts[i] += 1;
          mSeries[e.merchant]![i] += e.amount;
          break;
        }
      }
    }

    final winLabel = mode == SummaryRangeMode.month
        ? '${monthNames[(month ?? now.month) - 1]} ${year ?? now.year}'
        : mode == SummaryRangeMode.year
            ? 'Year ${year ?? now.year}'
            : mode == SummaryRangeMode.all
                ? 'All Time'
                : g.windowLabel;

    final unitLabel = mode == SummaryRangeMode.month
        ? 'week'
        : (mode == SummaryRangeMode.year || mode == SummaryRangeMode.all)
            ? 'month'
            : g.unit;

    return CategoryReport(
      category: category,
      countsAsExpense: isExpenseCat,
      granularity: g,
      windowLabel: winLabel,
      unit: unitLabel,
      categoryTotal: catTotal,
      overallTotal: peerTotal,
      shareOfOverallPct:
          peerTotal > 0 ? (catTotal / peerTotal * 100).round() : 0,
      txCount: catWin.length,
      avgPerTx: catWin.isNotEmpty ? catTotal / catWin.length : 0,
      buckets: [
        for (var i = 0; i < bList.length; i++)
          BucketPoint(
            label: bList[i].label,
            amount: bAmounts[i],
            count: bCounts[i],
          ),
      ],
      merchants: rankDetailed(catWin, (e) => e.merchant, catTotal),
      merchantSeries: mSeries,
      transactions: catWin,
    );
  }
}
