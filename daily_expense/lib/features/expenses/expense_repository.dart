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
    final todayList = on(now);
    final todayTotal = todayList.fold<double>(0, (sum, e) => sum + e.amount);
    UpiListenerBridge.instance.syncDailyProgress(
      todaySpent: todayTotal,
      todayCount: todayList.length,
    );
  }

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    try {
      final body = await _api.send('GET', '/v1/transactions') as List<dynamic>;
      _expenses = body
          .map((item) => Expense.fromJson(item as Map<String, dynamic>))
          .toList();
      _loaded = true;
      _syncTodayToNative();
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

  /// Uploads a PDF, CSV, or XLSX bank statement for parsing & preview without
  /// saving rows yet. Throws [ApiException] if encrypted or invalid.
  Future<StatementPreview> previewBankStatement({
    required Uint8List bytes,
    required String filename,
    String? password,
  }) async {
    final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
    final body = await _api.uploadFile(
      '/v1/transactions/import/preview',
      bytes: bytes,
      filename: filename,
      fields: {
        'tz_offset_minutes': offsetMinutes,
        if (password != null && password.isNotEmpty) 'password': password,
      },
    ) as Map<String, dynamic>;
    return StatementPreview.fromJson(body);
  }

  /// Saves approved statement rows under their original dates and refreshes
  /// the local transaction cache.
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
    _syncTodayToNative();
    notifyListeners();
    return saved;
  }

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
      await load(force: true);
    } else {
      notifyListeners();
    }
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

  double totalOn(DateTime day) =>
      on(day).fold<double>(0, (sum, e) => sum + e.amount);
}
