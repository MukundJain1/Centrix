import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import 'expense.dart';

class ExpenseRepository extends ChangeNotifier {
  ExpenseRepository._();

  static final ExpenseRepository instance = ExpenseRepository._();

  final ApiClient _api = ApiClient.instance;
  List<Expense> _expenses = [];
  bool _loaded = false;

  List<Expense> get all => List.unmodifiable(_expenses);
  bool get isLoaded => _loaded;

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    try {
      final body = await _api.send('GET', '/v1/transactions') as List<dynamic>;
      _expenses = body
          .map((item) => Expense.fromJson(item as Map<String, dynamic>))
          .toList();
      _loaded = true;
      notifyListeners();
    } catch (_) {
      // Keep existing in-memory list if offline.
    }
  }

  Future<Map<String, dynamic>?> fetchSummary(String granularity) async {
    try {
      final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
      final uri = Uri(
        path: '/v1/transactions/summary',
        queryParameters: {
          'granularity': granularity,
          'tz_offset_minutes': '$offsetMinutes',
        },
      ).toString();
      final body = await _api.send('GET', uri);
      if (body is Map<String, dynamic>) return body;
    } catch (_) {
      // Fall back to local SummaryCalc when offline.
    }
    return null;
  }

  Future<Map<String, dynamic>?> fetchCategorySummary(
    String category,
    String granularity,
  ) async {
    try {
      final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
      final uri = Uri(
        path:
            '/v1/transactions/summary/category/${Uri.encodeComponent(category)}',
        queryParameters: {
          'granularity': granularity,
          'tz_offset_minutes': '$offsetMinutes',
        },
      ).toString();
      final body = await _api.send('GET', uri);
      if (body is Map<String, dynamic>) return body;
    } catch (_) {
      // Fall back to local SummaryCalc when offline.
    }
    return null;
  }

  /// Records a spend on the backend (with auto-categorization & deduplication)
  /// and updates local listeners immediately.
  Future<Expense> record({
    required double amount,
    required String merchant,
    String? payeeVpa,
    String? category,
    String source = 'manual',
    String? utrRef,
    String? rawNote,
    DateTime? occurredAt,
  }) async {
    final body = await _api.send(
      'POST',
      '/v1/transactions',
      data: {
        'amount': amount,
        'merchant': merchant,
        'payee_vpa': payeeVpa,
        'category': category,
        'source': source,
        'utr_ref': utrRef,
        'raw_note': rawNote,
        'occurred_at': (occurredAt ?? DateTime.now()).toUtc().toIso8601String(),
      },
    ) as Map<String, dynamic>;

    final saved = Expense.fromJson(body);
    final idx = _expenses.indexWhere((e) => e.id != null && e.id == saved.id);
    if (idx >= 0) {
      _expenses[idx] = saved;
    } else {
      _expenses.insert(0, saved);
    }
    notifyListeners();
    return saved;
  }

  /// Updates a transaction's category and optionally saves a permanent rule
  /// for this merchant/VPA on the backend.
  Future<void> recategorize(
    Expense expense,
    String newCategory, {
    bool rememberRule = true,
  }) async {
    final id = expense.id;
    if (id == null) return;

    final body = await _api.send(
      'PATCH',
      '/v1/transactions/$id',
      data: {
        'category': newCategory,
        'remember_rule': rememberRule,
        'apply_to_past_other': rememberRule,
      },
    ) as Map<String, dynamic>;

    final updated = Expense.fromJson(body);
    final idx = _expenses.indexWhere((e) => e.id == id);
    if (idx >= 0) {
      _expenses[idx] = updated;
    }

    if (rememberRule) {
      // Refresh list so any past 'Other' spends from this payee also update.
      await load(force: true);
    } else {
      notifyListeners();
    }
  }

  void add(Expense expense) {
    _expenses.insert(0, expense);
    notifyListeners();
    record(
      amount: expense.amount,
      merchant: expense.merchant,
      payeeVpa: expense.payeeVpa,
      category: expense.category,
      source: expense.source,
      utrRef: expense.utrRef,
      occurredAt: expense.date,
    ).catchError((_) => expense);
  }

  Future<void> clearAll() async {
    await _api.send('DELETE', '/v1/transactions');
    _expenses = [];
    notifyListeners();
  }

  void clear() {
    _expenses = [];
    _loaded = false;
    notifyListeners();
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  List<Expense> on(DateTime day) {
    final list = _expenses.where((e) => _sameDay(e.date, day)).toList();
    list.sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  double totalOn(DateTime day) =>
      on(day).fold<double>(0, (sum, e) => sum + e.amount);
}
