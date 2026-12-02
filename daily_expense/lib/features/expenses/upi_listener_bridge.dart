import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'expense_repository.dart';

enum AutoTrackingMode { none, notification, sms }

enum SmsPermissionOutcome { granted, denied, permanentlyDenied }

class UpiListenerBridge {
  UpiListenerBridge._();

  static final UpiListenerBridge instance = UpiListenerBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.example.daily_expense/upi_listener');

  bool _initialized = false;
  bool _flushing = false;
  Timer? _retryTimer;

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  void init() {
    if (!isSupported) return;
    if (!_initialized) {
      _initialized = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onPendingUpdated') {
          await flushPending();
        }
      });
      // Periodic retry every 12s so queued offline payments sync automatically
      // as soon as the laptop server / adb reverse comes back online.
      _retryTimer?.cancel();
      _retryTimer = Timer.periodic(const Duration(seconds: 12), (_) {
        flushPending();
      });
    }
    flushPending();
  }

  Future<AutoTrackingMode> getTrackingMode() async {
    if (!isSupported) return AutoTrackingMode.none;
    try {
      final raw = await _channel.invokeMethod<String>('getTrackingMode');
      switch (raw) {
        case 'notification':
          return AutoTrackingMode.notification;
        case 'sms':
          return AutoTrackingMode.sms;
        default:
          return AutoTrackingMode.none;
      }
    } catch (_) {
      return AutoTrackingMode.none;
    }
  }

  Future<void> setTrackingMode(AutoTrackingMode mode) async {
    if (!isSupported) return;
    await _channel.invokeMethod('setTrackingMode', {'mode': mode.name});
  }

  Future<bool> isPermissionGranted() async {
    if (!isSupported) return false;
    try {
      final granted =
          await _channel.invokeMethod<bool>('isPermissionGranted');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openNotificationSettings() async {
    if (!isSupported) return;
    await _channel.invokeMethod('openNotificationSettings');
  }

  Future<bool> isSmsPermissionGranted() async {
    if (!isSupported) return false;
    try {
      final granted =
          await _channel.invokeMethod<bool>('isSmsPermissionGranted');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<SmsPermissionOutcome> requestSmsPermission() async {
    if (!isSupported) return SmsPermissionOutcome.denied;
    final res =
        await _channel.invokeMethod<String>('requestSmsPermission');
    switch (res) {
      case 'granted':
        return SmsPermissionOutcome.granted;
      case 'permanently_denied':
        return SmsPermissionOutcome.permanentlyDenied;
      default:
        return SmsPermissionOutcome.denied;
    }
  }

  Future<bool> isReadSmsPermissionGranted() async {
    if (!isSupported) return false;
    try {
      final granted =
          await _channel.invokeMethod<bool>('isReadSmsPermissionGranted');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<SmsPermissionOutcome> requestReadSmsPermission() async {
    if (!isSupported) return SmsPermissionOutcome.denied;
    final res =
        await _channel.invokeMethod<String>('requestReadSmsPermission');
    switch (res) {
      case 'granted':
        return SmsPermissionOutcome.granted;
      case 'permanently_denied':
        return SmsPermissionOutcome.permanentlyDenied;
      default:
        return SmsPermissionOutcome.denied;
    }
  }

  String _resolveModeFromItem(Map<String, dynamic> item) {
    final explicit = item['payment_mode'] as String?;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final vpa = item['payee_vpa'] as String?;
    final raw = (item['raw_note'] as String? ?? '').toLowerCase();
    if ((vpa != null && vpa.isNotEmpty) || raw.contains('upi')) {
      return 'upi';
    }
    return 'bank';
  }

  Future<int> scanAndImportPastSms({
    required int days,
    void Function(int processed, int total, int imported)? onProgress,
  }) async {
    if (!isSupported) return 0;

    var syntheticPct = 5;
    onProgress?.call(syntheticPct, 100, 0);
    final scanTicker = Timer.periodic(const Duration(milliseconds: 120), (t) {
      if (syntheticPct < 38) {
        syntheticPct += 3;
        onProgress?.call(syntheticPct, 100, 0);
      }
    });

    List<dynamic>? rawList;
    try {
      rawList = await _channel.invokeMethod<List<dynamic>>(
        'scanPastSmsInbox',
        {'days': days},
      );
    } finally {
      scanTicker.cancel();
    }

    if (rawList == null || rawList.isEmpty) {
      onProgress?.call(100, 100, 0);
      return 0;
    }

    final total = rawList.length;
    onProgress?.call((total * 0.42).round(), total, 0);

    final payloads = <Map<String, dynamic>>[];
    for (final raw in rawList) {
      final item = Map<String, dynamic>.from(raw as Map);
      final amount = (item['amount'] as num?)?.toDouble() ?? 0;
      if (amount <= 0) continue;

      final rawOccurred = item['occurred_at'] as String?;
      final occurredAt = rawOccurred != null
          ? DateTime.tryParse(rawOccurred)?.toLocal()
          : DateTime.now();

      payloads.add({
        'amount': amount,
        'merchant': (item['merchant'] as String?) ?? 'Bank SMS',
        'payee_vpa': item['payee_vpa'],
        'tx_type': (item['tx_type'] as String?) ?? 'expense',
        'payment_mode': _resolveModeFromItem(item),
        'source': 'sms',
        'utr_ref': item['utr_ref'],
        'raw_note': item['raw_note'],
        'occurred_at': (occurredAt ?? DateTime.now()).toUtc().toIso8601String(),
      });
    }

    var currentStep = (total * 0.45).round();
    final maxStep = (total * 0.92).round();
    onProgress?.call(currentStep, total, 0);

    final uploadTicker = Timer.periodic(const Duration(milliseconds: 140), (t) {
      if (currentStep < maxStep) {
        currentStep = (currentStep + (total / 25).ceil()).clamp(0, maxStep);
        onProgress?.call(currentStep, total, 0);
      }
    });

    int imported = 0;
    try {
      imported = await ExpenseRepository.instance.recordBatch(payloads);
    } finally {
      uploadTicker.cancel();
    }

    onProgress?.call(total, total, imported);
    return imported;
  }

  Future<bool> isPostNotificationGranted() async {
    if (!isSupported) return false;
    try {
      final granted =
          await _channel.invokeMethod<bool>('isPostNotificationGranted');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPostNotificationPermission() async {
    if (!isSupported) return false;
    try {
      final granted = await _channel
          .invokeMethod<bool>('requestPostNotificationPermission');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> syncNotificationConfig({
    required String tone,
    required bool autoCaptureEnabled,
    required bool budgetAlertsEnabled,
    required int alertThreshold,
    required bool dailyReminderEnabled,
    required int reminderMinutes,
    required bool milestoneEnabled,
    required bool hideAmounts,
    required bool quietEnabled,
    required int quietStartMinutes,
    required int quietEndMinutes,
    required String currency,
    required bool indianGrouping,
    double? dailyLimit,
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('syncNotificationConfig', {
        'tone': tone,
        'auto_capture_enabled': autoCaptureEnabled,
        'budget_alerts_enabled': budgetAlertsEnabled,
        'alert_threshold': alertThreshold,
        'daily_reminder_enabled': dailyReminderEnabled,
        'reminder_minutes': reminderMinutes,
        'milestone_enabled': milestoneEnabled,
        'hide_amounts': hideAmounts,
        'quiet_enabled': quietEnabled,
        'quiet_start_minutes': quietStartMinutes,
        'quiet_end_minutes': quietEndMinutes,
        'currency': currency,
        'indian_grouping': indianGrouping,
        'daily_limit': dailyLimit,
      });
    } catch (_) {}
  }

  Future<void> syncDailyProgress({
    required double todaySpent,
    required int todayCount,
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('syncDailyProgress', {
        'today_spent': todaySpent,
        'today_count': todayCount,
      });
    } catch (_) {}
  }

  Future<void> sendPreviewNotification() async {
    if (!isSupported) return;
    await _channel.invokeMethod('sendPreviewNotification');
  }

  Future<Map<String, int>> getYearInReviewStats() async {
    if (!isSupported) return const {};
    try {
      final raw = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('getYearInReviewStats');
      if (raw == null) return const {};
      return raw.map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
    } catch (_) {
      return const {};
    }
  }

  Future<void> openAppSettings() async {
    if (!isSupported) return;
    await _channel.invokeMethod('openAppSettings');
  }

  /// Reads pending offline transactions and ONLY deletes them from native
  /// storage once the server has confirmed saving them.
  Future<int> flushPending() async {
    if (!isSupported || _flushing) return 0;
    _flushing = true;
    int syncedCount = 0;
    final ackIds = <String>[];

    try {
      final rawList =
          await _channel.invokeMethod<List<dynamic>>('consumePending');
      if (rawList == null || rawList.isEmpty) return 0;

      for (final raw in rawList) {
        final item = Map<String, dynamic>.from(raw as Map);
        final qid = item['qid'] as String?;
        final amount = (item['amount'] as num?)?.toDouble() ?? 0;
        final merchant = (item['merchant'] as String?) ?? 'UPI Payment';

        if (amount <= 0) {
          if (qid != null && qid.isNotEmpty) ackIds.add(qid);
          continue;
        }

        final rawOccurred = item['occurred_at'] as String?;
        final occurredAt = rawOccurred != null
            ? DateTime.tryParse(rawOccurred)?.toLocal()
            : DateTime.now();

        try {
          await ExpenseRepository.instance.record(
            amount: amount,
            merchant: merchant,
            payeeVpa: item['payee_vpa'] as String?,
            txType: (item['tx_type'] as String?) ?? 'expense',
            paymentMode: _resolveModeFromItem(item),
            source: (item['source'] as String?) ?? 'upi_notification',
            utrRef: item['utr_ref'] as String?,
            rawNote: item['raw_note'] as String?,
            occurredAt: occurredAt,
          );
          if (qid != null && qid.isNotEmpty) ackIds.add(qid);
          syncedCount++;
        } catch (_) {
          // Server still unreachable or timed out: leave item in queue to retry later!
        }
      }

      if (ackIds.isNotEmpty) {
        await _channel.invokeMethod('ackPending', {'qids': ackIds});
      }
    } catch (_) {
    } finally {
      _flushing = false;
    }

    return syncedCount;
  }
}
