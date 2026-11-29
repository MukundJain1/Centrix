import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../auth/widgets/pin_verify_sheet.dart';
import '../expenses/expense_repository.dart';
import '../expenses/upi_listener_bridge.dart';
import 'app_settings.dart';
import 'widgets/notification_privacy_sheet.dart';
import 'widgets/settings_widgets.dart';
import '../statements/statement_import_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  AutoTrackingMode _selectedMode = AutoTrackingMode.none;
  bool _notifPermissionGranted = false;
  bool _smsPermissionGranted = false;
  bool _awaitingNotifGrant = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshTrackingState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshTrackingState();
      UpiListenerBridge.instance.flushPending();
    }
  }

  Future<void> _refreshTrackingState() async {
    if (!UpiListenerBridge.instance.isSupported) return;
    final mode = await UpiListenerBridge.instance.getTrackingMode();
    final notifOk = await UpiListenerBridge.instance.isPermissionGranted();
    final smsOk = await UpiListenerBridge.instance.isSmsPermissionGranted();

    var effectiveMode = mode;

    if (_awaitingNotifGrant) {
      _awaitingNotifGrant = false;
      if (notifOk) {
        await UpiListenerBridge.instance.setTrackingMode(
          AutoTrackingMode.notification,
        );
        effectiveMode = AutoTrackingMode.notification;
      }
    }

    if (effectiveMode == AutoTrackingMode.notification && !notifOk) {
      effectiveMode = AutoTrackingMode.none;
      await UpiListenerBridge.instance.setTrackingMode(AutoTrackingMode.none);
    } else if (effectiveMode == AutoTrackingMode.sms && !smsOk) {
      effectiveMode = AutoTrackingMode.none;
      await UpiListenerBridge.instance.setTrackingMode(AutoTrackingMode.none);
    }

    if (!mounted) return;
    setState(() {
      _selectedMode = effectiveMode;
      _notifPermissionGranted = notifOk;
      _smsPermissionGranted = smsOk;
    });
  }

  bool get _isNotifActive =>
      _selectedMode == AutoTrackingMode.notification && _notifPermissionGranted;

  bool get _isSmsActive =>
      _selectedMode == AutoTrackingMode.sms && _smsPermissionGranted;

  // ----------------------------------------- Notification Permission & Setup

  Future<bool> _prepareNotifications(BuildContext context) async {
    if (UpiListenerBridge.instance.isSupported) {
      final granted = await UpiListenerBridge.instance
          .requestPostNotificationPermission();
      if (!granted && context.mounted) {
        AppSnackbar.warning(
          context,
          'Allow notifications in Phone Settings so alerts can appear.',
        );
      }
    }
    if (context.mounted) {
      await askNotificationPrivacyIfNeeded(context);
    }
    return true;
  }

  Future<void> _onToggleAutoCaptureNotif(
    BuildContext context,
    AppSettings s,
    bool next,
  ) async {
    if (next) {
      await _prepareNotifications(context);
    }
    s.setAutoCaptureNotifications(next);
  }

  Future<void> _onToggleBudgetAlerts(
    BuildContext context,
    AppSettings s,
    bool next,
  ) async {
    if (next) {
      await _prepareNotifications(context);
    }
    s.setBudgetAlerts(next);
  }

  Future<void> _onToggleDailyReminder(
    BuildContext context,
    AppSettings s,
    bool next,
  ) async {
    if (next) {
      await _prepareNotifications(context);
    }
    s.setDailyReminder(next);
  }

  Future<void> _onToggleMilestones(
    BuildContext context,
    AppSettings s,
    bool next,
  ) async {
    if (next) {
      await _prepareNotifications(context);
    }
    s.setMilestoneAlerts(next);
  }

  Future<void> _sendSampleNotification(BuildContext context) async {
    await _prepareNotifications(context);
    await UpiListenerBridge.instance.sendPreviewNotification();
    if (context.mounted) {
      AppSnackbar.success(context, 'Sample notification sent!');
    }
  }

  // ----------------------------------------- Auto-Tracking Source Selection

  Future<void> _confirmDisableAutoTracking(BuildContext context) async {
    final turnOff = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.inputSurface,
        title: const Text(
          'Turn off automatic tracking?',
          style: TextStyle(color: AppColors.textPrimary),
        ),
        content: const Text(
          'New UPI payments will no longer be recorded automatically until you select an option again.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Keep Active',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Turn Off',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
    if (turnOff != true || !context.mounted) return;
    await UpiListenerBridge.instance.setTrackingMode(AutoTrackingMode.none);
    await _refreshTrackingState();
    if (context.mounted) {
      AppSnackbar.success(context, 'Automatic expense tracking turned off.');
    }
  }

  Future<void> _selectNotificationMode(BuildContext context) async {
    if (_isNotifActive) {
      await _confirmDisableAutoTracking(context);
      return;
    }

    final proceed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _TrackingTrustSheet(
        icon: Icons.verified_user_outlined,
        accentColor: AppColors.primaryAccent,
        badgeText: 'RECOMMENDED • 100% PRIVATE',
        title: 'Your Privacy Comes First',
        points: const [
          _TrustPoint(
            icon: Icons.payments_outlined,
            text: 'We only parse payment alerts from UPI & bank apps (super.money, GPay, PhonePe, Paytm, BHIM & banks) to log your expenses.',
          ),
          _TrustPoint(
            icon: Icons.visibility_off_outlined,
            text: 'We never read or track personal messages, WhatsApp chats, contacts, or OTPs—all other notifications are completely ignored on your phone.',
          ),
          _TrustPoint(
            icon: Icons.lock_outline_rounded,
            text: 'Android shows one standard system warning for all finance apps, but we use no other access—we never dismiss alerts, touch calls, or change phone settings.',
          ),
        ],
        primaryLabel: _notifPermissionGranted
            ? 'Enable UPI Auto-Tracker'
            : 'Continue to Enable',
        onPrimary: () => Navigator.pop(ctx, true),
      ),
    );

    if (proceed != true || !context.mounted) return;
    await _prepareNotifications(context);
    if (!context.mounted) return;

    if (_notifPermissionGranted) {
      await UpiListenerBridge.instance.setTrackingMode(
        AutoTrackingMode.notification,
      );
      await _refreshTrackingState();
      if (context.mounted) {
        AppSnackbar.success(
          context,
          'UPI Auto-Tracker enabled! Only payment alerts are parsed.',
        );
      }
      return;
    }

    try {
      _awaitingNotifGrant = true;
      await UpiListenerBridge.instance.openNotificationSettings();
    } on MissingPluginException {
      _awaitingNotifGrant = false;
      if (!context.mounted) return;
      AppSnackbar.error(
        context,
        'Please stop the app and run "flutter run" once to apply Android changes.',
      );
    } on PlatformException catch (e) {
      _awaitingNotifGrant = false;
      if (!context.mounted) return;
      AppSnackbar.error(
        context,
        e.message ?? 'Could not open Android Notification Access settings.',
      );
    }
  }

  Future<void> _selectSmsMode(BuildContext context) async {
    if (_isSmsActive) {
      await _confirmDisableAutoTracking(context);
      return;
    }

    final proceed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _TrackingTrustSheet(
        icon: Icons.sms_outlined,
        accentColor: AppColors.secondaryAccent,
        badgeText: 'SIMPLE POPUP • BANK SMS',
        title: 'Use Bank SMS Auto-Read',
        points: const [
          _TrustPoint(
            icon: Icons.account_balance_outlined,
            text: 'Please make sure SMS transaction alerts are active with your bank so debit messages arrive properly.',
          ),
          _TrustPoint(
            icon: Icons.lock_outline_rounded,
            text: 'Only official bank debit headers (like HDFCBK, SBIUPI, ICICIB) are parsed on-device. Personal chats and OTPs are completely ignored.',
          ),
          _TrustPoint(
            icon: Icons.check_circle_outline_rounded,
            text: 'Selecting this option uses only Bank SMS and pauses Notification Access so nothing is tracked twice.',
          ),
        ],
        primaryLabel: _smsPermissionGranted
            ? 'Switch to Bank SMS'
            : 'Allow SMS Permission',
        onPrimary: () => Navigator.pop(ctx, true),
      ),
    );

    if (proceed != true || !context.mounted) return;
    await _prepareNotifications(context);
    if (!context.mounted) return;

    try {
      if (_smsPermissionGranted) {
        await UpiListenerBridge.instance.setTrackingMode(AutoTrackingMode.sms);
        await _refreshTrackingState();
        if (context.mounted) {
          AppSnackbar.success(
            context,
            'Switched to Bank SMS Auto-Read. Ensure bank SMS alerts are active.',
          );
        }
        return;
      }

      final outcome = await UpiListenerBridge.instance.requestSmsPermission();
      if (outcome == SmsPermissionOutcome.granted) {
        await UpiListenerBridge.instance.setTrackingMode(AutoTrackingMode.sms);
        await _refreshTrackingState();
        if (context.mounted) {
          AppSnackbar.success(
            context,
            'Bank SMS tracking enabled! Ensure bank SMS alerts are active on your account.',
          );
        }
      } else if (outcome == SmsPermissionOutcome.permanentlyDenied) {
        await UpiListenerBridge.instance.openAppSettings();
      } else if (context.mounted) {
        AppSnackbar.warning(
          context,
          'SMS permission was not granted. You can enable it anytime here.',
        );
      }
    } on MissingPluginException {
      if (!context.mounted) return;
      AppSnackbar.error(
        context,
        'Please stop the app and run "flutter run" once to apply Android changes.',
      );
    }
  }

  // ----------------------------------------- Other Settings Actions

  Future<void> _toggleHideBalances(
    BuildContext context,
    AppSettings s,
    bool nextValue,
  ) async {
    if (!nextValue) {
      s.setHideBalances(false);
      return;
    }
    final verified = await showPinVerifySheet(
      context,
      title: 'Verify PIN to Hide Balances',
      subtitle: 'Enter your account PIN to enable balance privacy.',
    );
    if (verified) {
      s.setHideBalances(true);
    }
  }

  Future<void> _toggleAppLock(
    BuildContext context,
    AppSettings s,
    bool nextValue,
  ) async {
    if (!nextValue) {
      s.setAppLock(false);
      return;
    }
    final verified = await showPinVerifySheet(
      context,
      title: 'Verify PIN for App Lock',
      subtitle: 'Confirm your account PIN before turning on App Lock.',
    );
    if (verified) {
      s.setAppLock(true);
    }
  }

  Future<void> _pickPayday(BuildContext context, AppSettings s) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.sheetHandle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Select Payday Date',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Day of the month your salary is credited.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 220,
                child: GridView.builder(
                  itemCount: 31,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemBuilder: (context, index) {
                    final day = index + 1;
                    final selected = day == s.payday;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.pop(context, day),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.secondaryAccent
                              : AppColors.inputSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? AppColors.secondaryAccent
                                : Colors.white.withValues(alpha: 0.06),
                          ),
                        ),
                        child: Text(
                          '$day',
                          style: TextStyle(
                            color: selected
                                ? AppColors.background
                                : AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) {
      s.setPayday(picked);
    }
  }

  Future<TimeOfDay?> _showDarkTimePicker(
    BuildContext context,
    TimeOfDay initial,
  ) {
    return showTimePicker(
      context: context,
      initialTime: initial,
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppColors.secondaryAccent,
              surface: AppColors.inputSurface,
            ),
          ),
          child: child!,
        );
      },
    );
  }

  Future<void> _pickReminderTime(BuildContext context, AppSettings s) async {
    final picked = await _showDarkTimePicker(context, s.reminderTime);
    if (picked != null) s.setReminderTime(picked);
  }

  Future<void> _pickQuietStart(BuildContext context, AppSettings s) async {
    final picked = await _showDarkTimePicker(context, s.quietStart);
    if (picked != null) s.setQuietStart(picked);
  }

  Future<void> _pickQuietEnd(BuildContext context, AppSettings s) async {
    final picked = await _showDarkTimePicker(context, s.quietEnd);
    if (picked != null) s.setQuietEnd(picked);
  }

  Future<void> _confirmResetSettings(
    BuildContext context,
    AppSettings s,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.inputSurface,
        title: const Text(
          'Reset settings to defaults?',
          style: TextStyle(color: AppColors.textPrimary),
        ),
        content: const Text(
          'All display, calendar, notification, and privacy settings will return to their default values.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Reset',
              style: TextStyle(color: AppColors.secondaryAccent),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await s.resetToDefaults();
      if (context.mounted) {
        AppSnackbar.success(context, 'Settings reset to defaults.');
      }
    } on ApiException catch (e) {
      if (context.mounted) AppSnackbar.error(context, e.message);
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, 'Could not reset settings.');
      }
    }
  }

  Future<void> _confirmDeleteExpenses(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.inputSurface,
        title: const Text(
          'Delete all expenses?',
          style: TextStyle(color: AppColors.textPrimary),
        ),
        content: const Text(
          'This permanently removes every logged expense. Your Financial Baseline stays intact.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Continue',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final verified = await showPinVerifySheet(
      context,
      title: 'Confirm Deletion with PIN',
      subtitle: 'Enter your account PIN to permanently delete all expenses.',
    );
    if (!verified || !context.mounted) return;

    try {
      await ExpenseRepository.instance.clearAll();
      if (context.mounted) {
        AppSnackbar.success(context, 'All expenses deleted.');
      }
    } on ApiException catch (e) {
      if (context.mounted) AppSnackbar.error(context, e.message);
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, 'Could not delete expenses.');
      }
    }
  }

  String _ordinalDay(int day) {
    if (day >= 11 && day <= 13) return '${day}th';
    switch (day % 10) {
      case 1:
        return '${day}st';
      case 2:
        return '${day}nd';
      case 3:
        return '${day}rd';
      default:
        return '${day}th';
    }
  }

  String _toneSubtitle(NotificationTone tone) {
    switch (tone) {
      case NotificationTone.playful:
        return 'Witty roommate vibe ("Caught that Swiggy order 🍕")';
      case NotificationTone.friendly:
        return 'Warm & supportive ("Logged ₹240 at Swiggy under Food")';
      case NotificationTone.direct:
        return 'Crisp & minimal ("₹240 · Swiggy (Food)")';
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final budgetPhrase = settings.dailyLimit != null && settings.dailyLimit! > 0
        ? settings.yourTodayBudgetPhrase(settings.dailyLimit!)
        : 'your budget for today';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: AppColors.primaryAccent),
        title: const Text(
          'Settings',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListenableBuilder(
              listenable: settings,
              builder: (context, _) {
                return ListView(
                  padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 32),
                  children: [
                    if (UpiListenerBridge.instance.isSupported)
                      SettingsSection(
                        title: 'Automatic Tracking (Choose One)',
                        children: [
                          _ExclusiveTrackingOptionTile(
                            title: 'UPI Notification Access',
                            badge: 'RECOMMENDED',
                            accentColor: AppColors.primaryAccent,
                            subtitle: _isNotifActive
                                ? 'Selected • Capturing super.money, GPay, PhonePe, Paytm & bank alerts'
                                : 'Best accuracy. Instantly logs all UPI payments in real time.',
                            selected: _isNotifActive,
                            onTap: () => _selectNotificationMode(context),
                          ),
                          _ExclusiveTrackingOptionTile(
                            title: 'Bank SMS Auto-Read',
                            badge: 'SIMPLE POPUP',
                            accentColor: AppColors.secondaryAccent,
                            subtitle: _isSmsActive
                                ? 'Selected • Reading official bank debit SMS (ensure bank SMS is ON)'
                                : 'Simple one-tap popup. Works when your bank sends debit SMS.',
                            selected: _isSmsActive,
                            onTap: () => _selectSmsMode(context),
                          ),
                        ],
                      ),
                    SettingsSection(
                      title: 'Notifications & Tone',
                      children: [
                        SettingsChoiceTile<NotificationTone>(
                          title: 'Message tone',
                          subtitle: _toneSubtitle(settings.notificationTone),
                          value: settings.notificationTone,
                          options: const {
                            NotificationTone.playful: 'Playful',
                            NotificationTone.friendly: 'Friendly',
                            NotificationTone.direct: 'Just the facts',
                          },
                          onChanged: settings.setNotificationTone,
                        ),
                        SettingsSwitchTile(
                          title: 'Auto-capture expense alerts',
                          subtitle: 'Notify when a UPI or bank spend is logged automatically',
                          value: settings.autoCaptureNotifications,
                          onChanged: (v) =>
                              _onToggleAutoCaptureNotif(context, settings, v),
                        ),
                        SettingsSwitchTile(
                          title: 'Budget threshold alerts',
                          subtitle:
                              'Warn me when spending crosses my chosen % of $budgetPhrase',
                          value: settings.budgetAlerts,
                          onChanged: (v) =>
                              _onToggleBudgetAlerts(context, settings, v),
                        ),
                        SettingsSliderTile(
                          title: 'Warn me at',
                          valueLabel: '${settings.alertThreshold}% used',
                          value: settings.alertThreshold.toDouble(),
                          min: 50,
                          max: 100,
                          divisions: 10,
                          enabled: settings.budgetAlerts,
                          onChanged: (v) =>
                              settings.setAlertThreshold(v.round()),
                        ),
                        SettingsSwitchTile(
                          title: 'Daily check-in reminder',
                          subtitle:
                              'End-of-day wrap-up comparing spends against $budgetPhrase',
                          value: settings.dailyReminder,
                          onChanged: (v) =>
                              _onToggleDailyReminder(context, settings, v),
                        ),
                        SettingsActionTile(
                          title: 'Reminder time',
                          value: settings.reminderTime.format(context),
                          enabled: settings.dailyReminder,
                          onTap: () => _pickReminderTime(context, settings),
                        ),
                        SettingsSwitchTile(
                          title: 'Milestone celebrations',
                          subtitle: 'Celebrate zero-spend days, streaks & tracking milestones',
                          value: settings.milestoneAlerts,
                          onChanged: (v) =>
                              _onToggleMilestones(context, settings, v),
                        ),
                        SettingsSwitchTile(
                          title: 'Hide amounts on lock screen',
                          subtitle: 'Masks rupee amounts in notification previews for privacy',
                          value: settings.hideNotificationAmounts,
                          onChanged: settings.setHideNotificationAmounts,
                        ),
                        SettingsSwitchTile(
                          title: 'Quiet hours',
                          subtitle:
                              'Log spends silently without buzzing (${settings.quietStart.format(context)} – ${settings.quietEnd.format(context)})',
                          value: settings.quietHoursEnabled,
                          onChanged: settings.setQuietHoursEnabled,
                        ),
                        SettingsActionTile(
                          title: 'Quiet hours start',
                          value: settings.quietStart.format(context),
                          enabled: settings.quietHoursEnabled,
                          onTap: () => _pickQuietStart(context, settings),
                        ),
                        SettingsActionTile(
                          title: 'Quiet hours end',
                          value: settings.quietEnd.format(context),
                          enabled: settings.quietHoursEnabled,
                          onTap: () => _pickQuietEnd(context, settings),
                        ),
                        if (UpiListenerBridge.instance.isSupported)
                          SettingsActionTile(
                            title: 'Preview notification',
                            subtitle: 'Send a sample alert using your selected tone & lock-screen setting',
                            value: 'Test',
                            onTap: () => _sendSampleNotification(context),
                          ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Display & Privacy',
                      children: [
                        SettingsSwitchTile(
                          title: 'Hide balances by default',
                          subtitle: 'Masks dashboard amounts until tapped (PIN required to enable)',
                          value: settings.hideBalances,
                          onChanged: (v) =>
                              _toggleHideBalances(context, settings, v),
                        ),
                        SettingsChoiceTile<GroupingStyle>(
                          title: 'Number format',
                          subtitle: 'Example: ${settings.money(1234567)}',
                          value: settings.grouping,
                          options: const {
                            GroupingStyle.auto: 'Auto',
                            GroupingStyle.indian: 'Indian (12,34,567)',
                            GroupingStyle.international:
                                'International (1,234,567)',
                          },
                          onChanged: settings.setGrouping,
                        ),
                        SettingsActionTile(
                          title: 'Currency',
                          subtitle: 'Change it in Edit Baseline',
                          value: settings.currency,
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Salary Cycle & Calendar',
                      children: [
                        SettingsActionTile(
                          title: 'Payday date',
                          subtitle: 'Monthly salary credit day',
                          value: '${_ordinalDay(settings.payday)} of month',
                          onTap: () => _pickPayday(context, settings),
                        ),
                        SettingsChoiceTile<WeekStart>(
                          title: 'Week starts on',
                          value: settings.weekStart,
                          options: const {
                            WeekStart.monday: 'Monday',
                            WeekStart.sunday: 'Sunday',
                            WeekStart.saturday: 'Saturday',
                          },
                          onChanged: settings.setWeekStart,
                        ),
                        SettingsChoiceTile<CalendarView>(
                          title: 'Default view',
                          subtitle: 'How the dashboard calendar opens',
                          value: settings.defaultCalendarView,
                          options: const {
                            CalendarView.week: 'Week',
                            CalendarView.month: 'Month',
                          },
                          onChanged: settings.setDefaultCalendarView,
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Security',
                      children: [
                        SettingsSwitchTile(
                          title: 'App lock',
                          subtitle:
                              'Require your account PIN when opening the app',
                          value: settings.appLock,
                          onChanged: (v) =>
                              _toggleAppLock(context, settings, v),
                        ),
                      ],
                    ),

                    SettingsSection(
                      title: 'Data & Reset',
                      children: [
                        SettingsActionTile(
                          title: 'Import bank statement',
                          subtitle: 'Upload PDF, CSV, or Excel to log past spends under their exact dates',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const StatementImportScreen(),
                            ),
                          ),
                        ),
                        SettingsActionTile(
                          title: 'Reset settings to defaults',
                          subtitle: 'Restore all preferences to initial values',
                          onTap: () => _confirmResetSettings(context, settings),
                        ),
                        SettingsActionTile(
                          title: 'Delete all expenses',
                          subtitle:
                              'Requires confirmation and your account PIN',
                          danger: true,
                          onTap: () => _confirmDeleteExpenses(context),
                        ),
                      ],
                    ),
                    const SettingsSection(
                      title: 'About',
                      children: [
                        SettingsActionTile(title: 'Version', value: '1.0.0'),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ExclusiveTrackingOptionTile extends StatelessWidget {
  const _ExclusiveTrackingOptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final stateColor = selected ? AppColors.success : accentColor;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? AppColors.success
                      : Colors.white.withValues(alpha: 0.28),
                  width: 2,
                ),
              ),
              padding: const EdgeInsets.all(3.5),
              child: selected
                  ? const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.success,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (badge != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: accentColor.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            badge!,
                            style: TextStyle(
                              color: accentColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: stateColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: stateColor.withValues(alpha: 0.45)),
              ),
              child: Text(
                selected ? 'Active' : 'Select',
                style: TextStyle(
                  color: stateColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrustPoint {
  const _TrustPoint({required this.icon, required this.text});

  final IconData icon;
  final String text;
}

class _TrackingTrustSheet extends StatelessWidget {
  const _TrackingTrustSheet({
    required this.icon,
    required this.accentColor,
    required this.badgeText,
    required this.title,
    required this.points,
    required this.primaryLabel,
    required this.onPrimary,
  });

  final IconData icon;
  final Color accentColor;
  final String badgeText;
  final String title;
  final List<_TrustPoint> points;
  final String primaryLabel;
  final VoidCallback onPrimary;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(
            color: accentColor.withValues(alpha: 0.35),
            width: 1.2,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.sheetHandle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: accentColor.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Icon(icon, color: accentColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        badgeText,
                        style: TextStyle(
                          color: accentColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 17.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.inputSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < points.length; i++) ...[
                    if (i > 0) const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(points[i].icon, size: 18, color: accentColor),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            points[i].text,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: onPrimary,
                style: ElevatedButton.styleFrom(
                  backgroundColor: accentColor,
                  foregroundColor: AppColors.background,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(
                  primaryLabel,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(
                'Not Now',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
