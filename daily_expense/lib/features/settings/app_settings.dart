import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';
import '../../core/utils/currency_format.dart';
import '../auth/data/auth_repository.dart';
import '../expenses/upi_listener_bridge.dart';
import '../onboarding/budget_storage.dart';

enum GroupingStyle { auto, indian, international }

enum WeekStart { monday, sunday, saturday }

enum CalendarView { week, month }

enum NotificationTone { playful, friendly, direct }

class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  final ApiClient _api = ApiClient.instance;
  Future<void>? _loading;

  Future<void> ensureLoaded() => _loading ??= _loadLocal();

  // ---- values -----------------------------------------------------------

  String currency = '₹';
  int payday = 1;
  double? dailyLimit;

  GroupingStyle grouping = GroupingStyle.auto;
  WeekStart weekStart = WeekStart.monday;
  CalendarView defaultCalendarView = CalendarView.week;

  // Notifications & Tone
  NotificationTone notificationTone = NotificationTone.friendly;

  /// true  → every notification picks a fresh message from the tone's bank
  ///         (never the same line twice in a row).
  /// false → always the classic, single message for the tone.
  bool notificationVariety = true;

  bool autoCaptureNotifications = true;

  bool budgetAlerts = true;
  int alertThreshold = 80;

  bool dailyReminder = false;
  TimeOfDay reminderTime = const TimeOfDay(hour: 21, minute: 0);

  bool milestoneAlerts = true;

  bool hideNotificationAmounts = true;
  bool notificationPrivacyAsked = false;

  bool quietHoursEnabled = true;
  TimeOfDay quietStart = const TimeOfDay(hour: 22, minute: 0); // 10:00 PM
  TimeOfDay quietEnd = const TimeOfDay(hour: 8, minute: 0); // 8:00 AM

  bool appLock = false;
  bool hideBalances = false;

  // ---- formatting helpers -----------------------------------------------

  bool get _useIndian {
    switch (grouping) {
      case GroupingStyle.auto:
        return currency == '₹';
      case GroupingStyle.indian:
        return true;
      case GroupingStyle.international:
        return false;
    }
  }

  String money(double value) =>
      CurrencyFormat.format(value, currency, indian: _useIndian);

  String maskedMoney(double value, {bool reveal = false}) {
    if (!hideBalances || reveal) return money(value);
    return '$currency •••••';
  }

  String compact(double value) =>
      CurrencyFormat.compact(value, indian: _useIndian);

  /// Formats the user's daily allowance phrasing consistently across the app.
  String yourTodayBudgetPhrase(double amount) => 'your ${money(amount)} for today';

  // ---- setters (save locally + sync to account & native Android) --------

  void setCurrency(String value) {
    currency = value;
    notifyListeners();
    _syncNativeNotificationConfig();
  }

  void setDailyLimit(double? limit) {
    if (limit == null || limit <= 0) return;
    if (dailyLimit == limit) return;
    dailyLimit = limit;
    _saveLocal();
    _syncNativeNotificationConfig();
  }

  void setPayday(int day) => _update(() => payday = day.clamp(1, 31));
  void setGrouping(GroupingStyle v) => _update(() => grouping = v);
  void setWeekStart(WeekStart v) => _update(() => weekStart = v);
  void setDefaultCalendarView(CalendarView v) =>
      _update(() => defaultCalendarView = v);

  void setNotificationTone(NotificationTone v) =>
      _update(() => notificationTone = v, pushServer: false);
  void setNotificationVariety(bool v) =>
      _update(() => notificationVariety = v, pushServer: false);
  void setAutoCaptureNotifications(bool v) =>
      _update(() => autoCaptureNotifications = v, pushServer: false);
  void setBudgetAlerts(bool v) => _update(() => budgetAlerts = v);
  void setAlertThreshold(int v) => _update(() => alertThreshold = v);
  void setDailyReminder(bool v) => _update(() => dailyReminder = v);
  void setReminderTime(TimeOfDay v) => _update(() => reminderTime = v);
  void setMilestoneAlerts(bool v) =>
      _update(() => milestoneAlerts = v, pushServer: false);

  void setHideNotificationAmounts(bool v) {
    _update(() {
      hideNotificationAmounts = v;
      notificationPrivacyAsked = true;
    }, pushServer: false);
  }

  void setQuietHoursEnabled(bool v) =>
      _update(() => quietHoursEnabled = v, pushServer: false);
  void setQuietStart(TimeOfDay v) =>
      _update(() => quietStart = v, pushServer: false);
  void setQuietEnd(TimeOfDay v) =>
      _update(() => quietEnd = v, pushServer: false);

  void setAppLock(bool v) => _update(() => appLock = v);
  void setHideBalances(bool v) => _update(() => hideBalances = v);

  void _update(VoidCallback change, {bool pushServer = true}) {
    change();
    notifyListeners();
    _saveLocal();
    _syncNativeNotificationConfig();
    if (pushServer) {
      _pushToServer();
    }
  }

  // NOTE: `notificationVariety` and the message bank
  // (NotificationMessageBank.instance.export()) still need to be passed to the
  // native Android notifier for the real notifications to rotate. See the
  // wiring note in the chat; this call is unchanged until the bridge is updated.
  Future<void> _syncNativeNotificationConfig() {
    return UpiListenerBridge.instance.syncNotificationConfig(
      tone: notificationTone.name,
      autoCaptureEnabled: autoCaptureNotifications,
      budgetAlertsEnabled: budgetAlerts,
      alertThreshold: alertThreshold,
      dailyReminderEnabled: dailyReminder,
      reminderMinutes: reminderTime.hour * 60 + reminderTime.minute,
      milestoneEnabled: milestoneAlerts,
      hideAmounts: hideNotificationAmounts,
      quietEnabled: quietHoursEnabled,
      quietStartMinutes: quietStart.hour * 60 + quietStart.minute,
      quietEndMinutes: quietEnd.hour * 60 + quietEnd.minute,
      currency: currency,
      indianGrouping: _useIndian,
      dailyLimit: dailyLimit,
    );
  }

  // ---- server sync ------------------------------------------------------

  Future<void> syncFromServer() async {
    try {
      final body = await _api.send('GET', '/v1/settings') as Map<String, dynamic>;
      _applyServerJson(body);
      notifyListeners();
      await _saveLocal();
      await _syncNativeNotificationConfig();
    } catch (_) {
      // Keep cached values if offline.
    }
  }

  Future<void> resetToDefaults() async {
    final body =
        await _api.send('POST', '/v1/settings/reset') as Map<String, dynamic>;
    _applyServerJson(body);
    notificationTone = NotificationTone.friendly;
    notificationVariety = true;
    autoCaptureNotifications = true;
    milestoneAlerts = true;
    hideNotificationAmounts = true;
    quietHoursEnabled = true;
    quietStart = const TimeOfDay(hour: 22, minute: 0);
    quietEnd = const TimeOfDay(hour: 8, minute: 0);
    notifyListeners();
    await _saveLocal();
    await _syncNativeNotificationConfig();
  }

  Future<void> _pushToServer() async {
    try {
      await _api.send(
        'PUT',
        '/v1/settings',
        data: {
          'grouping': grouping.name,
          'week_start': weekStart.name,
          'default_calendar_view': defaultCalendarView.name,
          'budget_alerts': budgetAlerts,
          'alert_threshold': alertThreshold,
          'daily_reminder': dailyReminder,
          'reminder_minutes': reminderTime.hour * 60 + reminderTime.minute,
          'app_lock': appLock,
          'hide_balances': hideBalances,
          'payday': payday,
        },
      );
    } catch (_) {
      // Will retry on next settings change.
    }
  }

  void _applyServerJson(Map<String, dynamic> json) {
    grouping = _enumByName(GroupingStyle.values, json['grouping'] as String?, grouping);
    weekStart = _enumByName(WeekStart.values, json['week_start'] as String?, weekStart);
    defaultCalendarView = _enumByName(
      CalendarView.values,
      json['default_calendar_view'] as String?,
      defaultCalendarView,
    );
    budgetAlerts = (json['budget_alerts'] as bool?) ?? budgetAlerts;
    alertThreshold = (json['alert_threshold'] as num?)?.toInt() ?? alertThreshold;
    dailyReminder = (json['daily_reminder'] as bool?) ?? dailyReminder;
    final mins = (json['reminder_minutes'] as num?)?.toInt();
    if (mins != null) {
      reminderTime = TimeOfDay(hour: mins ~/ 60, minute: mins % 60);
    }
    appLock = (json['app_lock'] as bool?) ?? appLock;
    hideBalances = (json['hide_balances'] as bool?) ?? hideBalances;
    final serverPayday = (json['payday'] as num?)?.toInt();
    if (serverPayday != null && serverPayday >= 1 && serverPayday <= 31) {
      payday = serverPayday;
    }
  }

  // ---- local cache ------------------------------------------------------

  static T _enumAt<T>(List<T> values, int? index, T fallback) {
    if (index == null || index < 0 || index >= values.length) return fallback;
    return values[index];
  }

  static T _enumByName<T extends Enum>(List<T> values, String? name, T fallback) {
    if (name == null) return fallback;
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }

  Future<void> _loadLocal() async {
    try {
      final p = await SharedPreferences.getInstance();
      grouping = _enumAt(GroupingStyle.values, p.getInt('st_grouping'), grouping);
      weekStart = _enumAt(WeekStart.values, p.getInt('st_week_start'), weekStart);
      defaultCalendarView = _enumAt(
        CalendarView.values,
        p.getInt('st_calendar_view'),
        defaultCalendarView,
      );
      notificationTone = _enumAt(
        NotificationTone.values,
        p.getInt('st_notif_tone'),
        notificationTone,
      );
      notificationVariety =
          p.getBool('st_notif_variety') ?? notificationVariety;
      autoCaptureNotifications =
          p.getBool('st_auto_capture_notif') ?? autoCaptureNotifications;
      budgetAlerts = p.getBool('st_alerts') ?? budgetAlerts;
      alertThreshold = p.getInt('st_threshold') ?? alertThreshold;
      dailyReminder = p.getBool('st_reminder') ?? dailyReminder;
      final minutes = p.getInt('st_reminder_minutes');
      if (minutes != null) {
        reminderTime = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
      }
      milestoneAlerts = p.getBool('st_milestone_alerts') ?? milestoneAlerts;
      hideNotificationAmounts =
          p.getBool('st_hide_notif_amounts') ?? hideNotificationAmounts;
      notificationPrivacyAsked =
          p.getBool('st_notif_privacy_asked') ?? notificationPrivacyAsked;
      quietHoursEnabled = p.getBool('st_quiet_enabled') ?? quietHoursEnabled;
      final qStart = p.getInt('st_quiet_start');
      if (qStart != null) {
        quietStart = TimeOfDay(hour: qStart ~/ 60, minute: qStart % 60);
      }
      final qEnd = p.getInt('st_quiet_end');
      if (qEnd != null) {
        quietEnd = TimeOfDay(hour: qEnd ~/ 60, minute: qEnd % 60);
      }
      appLock = p.getBool('st_app_lock') ?? appLock;
      hideBalances = p.getBool('st_hide_balances') ?? hideBalances;
      payday = p.getInt('st_payday') ?? payday;
      final savedLimit = p.getDouble('st_daily_limit');
      if (savedLimit != null && savedLimit > 0) {
        dailyLimit = savedLimit;
      }
    } catch (_) {}

    final me = AuthRepository.instance.currentUser.value;
    if (me != null) {
      currency = me.currency;
      if (me.payday != null) payday = me.payday!;
    } else {
      final budget = await BudgetStorage.load();
      if (budget != null) {
        currency = budget.currency;
        if (budget.payday != null) payday = budget.payday!;
      }
    }

    notifyListeners();
    await _syncNativeNotificationConfig();
  }

  Future<void> _saveLocal() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('st_grouping', grouping.index);
      await p.setInt('st_week_start', weekStart.index);
      await p.setInt('st_calendar_view', defaultCalendarView.index);
      await p.setInt('st_notif_tone', notificationTone.index);
      await p.setBool('st_notif_variety', notificationVariety);
      await p.setBool('st_auto_capture_notif', autoCaptureNotifications);
      await p.setBool('st_alerts', budgetAlerts);
      await p.setInt('st_threshold', alertThreshold);
      await p.setBool('st_reminder', dailyReminder);
      await p.setInt(
        'st_reminder_minutes',
        reminderTime.hour * 60 + reminderTime.minute,
      );
      await p.setBool('st_milestone_alerts', milestoneAlerts);
      await p.setBool('st_hide_notif_amounts', hideNotificationAmounts);
      await p.setBool('st_notif_privacy_asked', notificationPrivacyAsked);
      await p.setBool('st_quiet_enabled', quietHoursEnabled);
      await p.setInt('st_quiet_start', quietStart.hour * 60 + quietStart.minute);
      await p.setInt('st_quiet_end', quietEnd.hour * 60 + quietEnd.minute);
      await p.setBool('st_app_lock', appLock);
      await p.setBool('st_hide_balances', hideBalances);
      await p.setInt('st_payday', payday);
      if (dailyLimit != null && dailyLimit! > 0) {
        await p.setDouble('st_daily_limit', dailyLimit!);
      }
    } catch (_) {}
  }
}