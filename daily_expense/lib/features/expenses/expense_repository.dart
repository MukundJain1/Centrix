import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import '../statements/statement_models.dart';
import 'expense.dart';
import 'upi_listener_bridge.dart';

class ExpenseRepository extends ChangeNotifier {
  ExpenseRepository._();

  static final ExpenseRepository instance = ExpenseRepository._();

  final ApiClient _api = ApiClient.instance;
  List<Expense> _expenses = [];
  bool _loaded = false;

  List<Expense> get all => List.unmodifiable(_expenses);
  bool get isLoaded => _loaded;

  void _syncTodayToNative() {
    final now = DateTime.now();
    final todayExpenseList = on(now)
        .where(
          (e) =>
              e.isExpense &&
              !e.isFixedBill &&
              ExpenseCategories.countsAsExpense(e.category),
        )
        .toList();
    final todayTotal = todayExpenseList.fold<double>(
      0,
      (sum, e) => sum + e.dailyBudgetImpact,
    );
    UpiListenerBridge.instance.syncDailyProgress(
      todaySpent: todayTotal,
      todayCount: todayExpenseList.length,
    );
  }

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    await loadCategories();
    try {
      final body = await _api.send('GET', '/v1/transactions') as List<dynamic>;
      _expenses = body
          .map((item) => Expense.fromJson(item as Map<String, dynamic>))
          .toList();
      _loaded = true;
      _syncTodayToNative();
      notifyListeners();
    } catch (_) {}
  }

  // --------------------------------------------------- Category Management

  Future<void> loadCategories() async {
    try {
      final body = await _api.send('GET', '/v1/categories') as List<dynamic>;
      final parsed = body
          .map((item) => CategoryMeta.fromJson(item as Map<String, dynamic>))
          .toList();
      ExpenseCategories.setCategoriesFromServer(parsed);
      _syncTodayToNative();
      notifyListeners();
    } catch (_) {}
  }

  Future<CategoryMeta> createCustomCategory({
    required String name,
    required String iconKey,
    required String colorHex,
    required bool countsAsExpense,
  }) async {
    final body = await _api.send(
      'POST',
      '/v1/categories',
      data: {
        'name': name,
        'icon_key': iconKey,
        'color_hex': colorHex,
        'counts_as_expense': countsAsExpense,
      },
    ) as Map<String, dynamic>;

    final created = CategoryMeta.fromJson(body);
    await loadCategories();
    return created;
  }

  Future<CategoryMeta> updateCustomCategory(
    String categoryId, {
    String? name,
    String? iconKey,
    String? colorHex,
    bool? countsAsExpense,
  }) async {
    final body = await _api.send(
      'PATCH',
      '/v1/categories/$categoryId',
      data: {
        if (name != null) 'name': name,
        if (iconKey != null) 'icon_key': iconKey,
        if (colorHex != null) 'color_hex': colorHex,
        if (countsAsExpense != null) 'counts_as_expense': countsAsExpense,
      },
    ) as Map<String, dynamic>;

    final updated = CategoryMeta.fromJson(body);
    await loadCategories();
    await load(force: true);
    return updated;
  }

  Future<CategoryMeta> editBuiltinCategory(
    String builtinKey, {
    String? name,
    String? iconKey,
    String? colorHex,
    bool? countsAsExpense,
  }) async {
    final body = await _api.send(
      'PUT',
      '/v1/categories/builtin/${Uri.encodeComponent(builtinKey)}',
      data: {
        if (name != null) 'name': name,
        if (iconKey != null) 'icon_key': iconKey,
        if (colorHex != null) 'color_hex': colorHex,
        if (countsAsExpense != null) 'counts_as_expense': countsAsExpense,
      },
    ) as Map<String, dynamic>;

    final updated = CategoryMeta.fromJson(body);
    await loadCategories();
    await load(force: true);
    return updated;
  }

  Future<CategoryMeta> resetBuiltinCategory(String builtinKey) async {
    final body = await _api.send(
      'DELETE',
      '/v1/categories/builtin/${Uri.encodeComponent(builtinKey)}/reset',
    ) as Map<String, dynamic>;

    final reset = CategoryMeta.fromJson(body);
    await loadCategories();
    await load(force: true);
    return reset;
  }

  Future<void> deleteCustomCategory(
    String categoryId, {
    bool deleteTransactions = false,
  }) async {
    final uri = Uri(
      path: '/v1/categories/$categoryId',
      queryParameters: {'delete_transactions': '$deleteTransactions'},
    ).toString();
    await _api.send('DELETE', uri);
    await loadCategories();
    await load(force: true);
  }

  // --------------------------------------------------- Passbook Queries

  Future<Map<String, dynamic>?> fetchPassbook({
    String flow = 'all',
    String timeline = 'this_month',
    int? year,
    int? month,
    String? paymentMode,
    String? query,
  }) async {
    try {
      final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
      final params = <String, String>{
        'flow': flow,
        'timeline': timeline,
        'tz_offset_minutes': '$offsetMinutes',
        if (year != null) 'year': '$year',
        if (month != null) 'month': '$month',
        if (paymentMode != null && paymentMode.isNotEmpty)
          'payment_mode': paymentMode,
        if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      };
      final uri = Uri(
        path: '/v1/transactions/passbook',
        queryParameters: params,
      ).toString();
      final body = await _api.send('GET', uri);
      if (body is Map<String, dynamic>) return body;
    } catch (_) {}
    return null;
  }

  // --------------------------------------------------- Summary Queries

  Future<Map<String, dynamic>?> fetchSummary({
    String mode = 'recent',
    String granularity = 'weekly',
    int? year,
    int? month,
  }) async {
    try {
      final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
      final params = <String, String>{
        'mode': mode,
        'granularity': granularity,
        'tz_offset_minutes': '$offsetMinutes',
        if (year != null) 'year': '$year',
        if (month != null) 'month': '$month',
      };
      final uri = Uri(
        path: '/v1/transactions/summary',
        queryParameters: params,
      ).toString();
      final body = await _api.send('GET', uri);
      if (body is Map<String, dynamic>) return body;
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> fetchCategorySummary({
    required String category,
    String mode = 'recent',
    String granularity = 'weekly',
    int? year,
    int? month,
  }) async {
    try {
      final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
      final params = <String, String>{
        'mode': mode,
        'granularity': granularity,
        'tz_offset_minutes': '$offsetMinutes',
        if (year != null) 'year': '$year',
        if (month != null) 'month': '$month',
      };
      final uri = Uri(
        path:
            '/v1/transactions/summary/category/${Uri.encodeComponent(category)}',
        queryParameters: params,
      ).toString();
      final body = await _api.send('GET', uri);
      if (body is Map<String, dynamic>) return body;
    } catch (_) {}
    return null;
  }

  // --------------------------------------------------- Limits (Budgets)

  Future<Map<String, dynamic>?> fetchLimitsOverview({
    int? year,
    int? month,
  }) async {
    try {
      final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
      final params = <String, String>{
        'tz_offset_minutes': '$offsetMinutes',
        if (year != null) 'year': '$year',
        if (month != null) 'month': '$month',
      };
      final uri = Uri(
        path: '/v1/budgets',
        queryParameters: params,
      ).toString();
      final body = await _api.send('GET', uri);
      if (body is Map<String, dynamic>) return body;
    } catch (_) {}
    return null;
  }

  Future<void> upsertCategoryBudget({
    required String category,
    required double monthlyLimit,
    int alertPct = 80,
  }) async {
    final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
    final uri = Uri(
      path: '/v1/budgets',
      queryParameters: {'tz_offset_minutes': '$offsetMinutes'},
    ).toString();
    await _api.send(
      'PUT',
      uri,
      data: {
        'category': category,
        'monthly_limit': monthlyLimit,
        'alert_pct': alertPct,
      },
    );
    notifyListeners();
  }

  Future<void> deleteCategoryBudget(String budgetId) async {
    await _api.send('DELETE', '/v1/budgets/$budgetId');
    notifyListeners();
  }

  // --------------------------------------------------- Statement Import

  Future<StatementPreview> previewBankStatement({
    required Uint8List bytes,
    required String filename,
    String? password,
    void Function(StatementScanProgress progress)? onProgress,
  }) async {
    final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;

    onProgress?.call(
      const StatementScanProgress(
        label: 'Uploading statement...',
        done: 0,
        total: 0,
        pct: 0,
        found: 0,
        finished: false,
      ),
    );

    final startBody = await _api.uploadFile(
      '/v1/transactions/import/preview/start',
      bytes: bytes,
      filename: filename,
      fields: {
        'tz_offset_minutes': offsetMinutes,
        if (password != null && password.isNotEmpty) 'password': password,
      },
    ) as Map<String, dynamic>;

    final jobId = startBody['job_id'] as String;
    final initialPages = (startBody['total_pages'] as num?)?.toInt() ?? 0;

    onProgress?.call(
      StatementScanProgress(
        label: initialPages > 0 ? 'Reading pages' : 'Reading statement...',
        done: 0,
        total: initialPages,
        pct: 5,
        found: 0,
        finished: false,
      ),
    );

    while (true) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final statusBody = await _api.send(
        'GET',
        '/v1/transactions/import/preview/status/$jobId',
      ) as Map<String, dynamic>;

      final status = statusBody['status'] as String? ?? 'running';
      final label = statusBody['label'] as String? ?? 'Reading statement...';
      final done = (statusBody['done'] as num?)?.toInt() ?? 0;
      final total = (statusBody['total'] as num?)?.toInt() ?? 0;
      final pct = (statusBody['pct'] as num?)?.toInt() ?? 0;
      final found = (statusBody['found'] as num?)?.toInt() ?? 0;

      onProgress?.call(
        StatementScanProgress(
          label: label,
          done: done,
          total: total,
          pct: pct,
          found: found,
          finished: status == 'done',
        ),
      );

      if (status == 'done') {
        final result = statusBody['result'] as Map<String, dynamic>;
        return StatementPreview.fromJson(result);
      }
    }
  }

  Future<StatementConfirmResult> confirmBankStatement(
    List<StatementRowPreview> selectedRows,
  ) async {
    final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
    final uri = Uri(
      path: '/v1/transactions/import/confirm',
      queryParameters: {'tz_offset_minutes': '$offsetMinutes'},
    ).toString();

    final body = await _api.send(
      'POST',
      uri,
      data: {
        'rows': [for (final r in selectedRows) r.toConfirmJson()],
      },
    ) as Map<String, dynamic>;

    await load(force: true);
    return StatementConfirmResult.fromJson(body);
  }

  // --------------------------------------------------- Transaction Mutations

  Future<int> recordBatch(List<Map<String, dynamic>> payloads) async {
    if (payloads.isEmpty) return 0;
    final body = await _api.send(
      'POST',
      '/v1/transactions/batch',
      data: payloads,
    ) as Map<String, dynamic>;
    await load(force: true);
    return (body['imported_count'] as num?)?.toInt() ?? 0;
  }

  Future<Expense> record({
    required double amount,
    required String merchant,
    String? payeeVpa,
    String? category,
    String txType = 'expense',
    String? paymentMode,
    String? note,
    bool? isFixedBill,
    int? spreadMonths,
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
        'tx_type': txType,
        if (paymentMode != null) 'payment_mode': paymentMode,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        if (isFixedBill != null) 'is_fixed_bill': isFixedBill,
        if (spreadMonths != null) 'spread_months': spreadMonths,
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
    _syncTodayToNative();
    notifyListeners();
    return saved;
  }

  Future<void> updateTransactionDetails(
    Expense expense, {
    String? category,
    String? txType,
    String? paymentMode,
    bool? isFixedBill,
    int? spreadMonths,
    bool rememberRule = false,
  }) async {
    final id = expense.id;
    if (id == null) return;

    final body = await _api.send(
      'PATCH',
      '/v1/transactions/$id',
      data: {
        if (category != null) 'category': category,
        if (txType != null) 'tx_type': txType,
        if (paymentMode != null) 'payment_mode': paymentMode,
        if (isFixedBill != null) 'is_fixed_bill': isFixedBill,
        if (spreadMonths != null) 'spread_months': spreadMonths,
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
      await load(force: true);
    } else {
      _syncTodayToNative();
      notifyListeners();
    }
  }

  Future<void> recategorize(
    Expense expense,
    String newCategory, {
    bool rememberRule = true,
    bool? isFixedBill,
    int? spreadMonths,
  }) async {
    final id = expense.id;
    if (id == null) return;

    final body = await _api.send(
      'PATCH',
      '/v1/transactions/$id',
      data: {
        'category': newCategory,
        if (isFixedBill != null) 'is_fixed_bill': isFixedBill,
        if (spreadMonths != null) 'spread_months': spreadMonths,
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
      await load(force: true);
    } else {
      _syncTodayToNative();
      notifyListeners();
    }
  }

  Future<int> recategorizeMerchant({
    required String merchant,
    String? fromCategory,
    required String toCategory,
    bool rememberRule = true,
  }) async {
    final body = await _api.send(
      'POST',
      '/v1/transactions/recategorize-merchant',
      data: {
        'merchant': merchant,
        if (fromCategory != null && fromCategory.isNotEmpty)
          'from_category': fromCategory,
        'to_category': toCategory,
        'remember_rule': rememberRule,
      },
    ) as Map<String, dynamic>;

    final count = (body['updated_count'] as num?)?.toInt() ?? 0;
    await load(force: true);
    return count;
  }

  Future<void> deleteTransaction(Expense expense) async {
    final id = expense.id;
    if (id == null) return;
    await _api.send('DELETE', '/v1/transactions/$id');
    _expenses.removeWhere((e) => e.id == id);
    _syncTodayToNative();
    notifyListeners();
  }

  Future<void> deleteTransactionsInCategory(String category) async {
    await _api.send(
      'DELETE',
      '/v1/transactions/by-category/${Uri.encodeComponent(category)}',
    );
    _expenses.removeWhere((e) => e.category == category);
    _syncTodayToNative();
    notifyListeners();
  }

  Future<int> deleteByDateRange({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
    final uri = Uri(
      path: '/v1/transactions/by-range',
      queryParameters: {
        'start_date': fmt(startDate),
        'end_date': fmt(endDate),
        'tz_offset_minutes': '$offsetMinutes',
      },
    ).toString();

    final body = await _api.send('DELETE', uri) as Map<String, dynamic>;
    final count = (body['updated_count'] as num?)?.toInt() ?? 0;
    await load(force: true);
    return count;
  }

  void add(Expense expense) {
    _expenses.insert(0, expense);
    _syncTodayToNative();
    notifyListeners();
    record(
      amount: expense.amount,
      merchant: expense.merchant,
      payeeVpa: expense.payeeVpa,
      category: expense.category,
      txType: expense.txType,
      paymentMode: expense.paymentMode,
      note: expense.note,
      isFixedBill: expense.isFixedBill,
      spreadMonths: expense.spreadMonths,
      source: expense.source,
      utrRef: expense.utrRef,
      occurredAt: expense.date,
    ).catchError((_) => expense);
  }

  Future<void> clearAll() async {
    await _api.send('DELETE', '/v1/transactions');
    _expenses = [];
    _syncTodayToNative();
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

  double totalOn(DateTime day) => on(day)
      .where(
        (e) =>
            e.isExpense &&
            !e.isFixedBill &&
            ExpenseCategories.countsAsExpense(e.category),
      )
      .fold<double>(0, (sum, e) => sum + e.dailyBudgetImpact);
}
