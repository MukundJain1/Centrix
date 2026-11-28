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

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  void init() {
    if (!isSupported || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPendingUpdated') {
        await flushPending();
      }
    });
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

  Future<void> openAppSettings() async {
    if (!isSupported) return;
    await _channel.invokeMethod('openAppSettings');
  }

  Future<int> flushPending() async {
    if (!isSupported || _flushing) return 0;
    _flushing = true;
    int syncedCount = 0;

    try {
      final rawList =
          await _channel.invokeMethod<List<dynamic>>('consumePending');
      if (rawList == null || rawList.isEmpty) return 0;

      for (final raw in rawList) {
        final item = Map<String, dynamic>.from(raw as Map);
        final amount = (item['amount'] as num?)?.toDouble() ?? 0;
        final merchant = (item['merchant'] as String?) ?? 'UPI Payment';
        if (amount <= 0) continue;

        final rawOccurred = item['occurred_at'] as String?;
        final occurredAt = rawOccurred != null
            ? DateTime.tryParse(rawOccurred)?.toLocal()
            : DateTime.now();

        try {
          await ExpenseRepository.instance.record(
            amount: amount,
            merchant: merchant,
            payeeVpa: item['payee_vpa'] as String?,
            source: (item['source'] as String?) ?? 'upi_notification',
            utrRef: item['utr_ref'] as String?,
            rawNote: item['raw_note'] as String?,
            occurredAt: occurredAt,
          );
          syncedCount++;
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      _flushing = false;
    }

    return syncedCount;
  }
}