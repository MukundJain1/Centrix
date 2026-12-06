import 'dart:ui';

import 'package:flutter/cupertino.dart'
    show
        CupertinoActivityIndicator,
        CupertinoAlertDialog,
        CupertinoDatePicker,
        CupertinoDatePickerMode,
        CupertinoDialogAction,
        CupertinoSlider,
        CupertinoSwitch,
        CupertinoTextThemeData,
        CupertinoTheme,
        CupertinoThemeData,
        showCupertinoDialog;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../auth/widgets/pin_verify_sheet.dart';
import '../expenses/expense_repository.dart';
import '../expenses/upi_listener_bridge.dart';
import '../statements/statement_import_screen.dart';
import 'app_settings.dart';
import 'widgets/notification_privacy_sheet.dart';
import 'notification_messages.dart';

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
  bool _scanningSms = false;
  bool _syncing = false;

  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _offset = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(() {
      if (_scroll.hasClients) _offset.value = _scroll.offset;
    });
    _refreshTrackingState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshTrackingState();
      UpiListenerBridge.instance.flushPending();
    }
  }

  // =========================================================================
  //  LOGIC (unchanged behaviour)
  // =========================================================================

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

  Future<void> _syncQueueNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    HapticFeedback.lightImpact();
    final flushed = await UpiListenerBridge.instance.flushPending();
    await ExpenseRepository.instance.load(force: true);
    if (!mounted) return;
    setState(() => _syncing = false);
    AppSnackbar.success(
      context,
      flushed > 0
          ? 'Synced $flushed queued payment(s) to cloud!'
          : 'All transactions are synced!',
    );
  }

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
    HapticFeedback.selectionClick();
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
    HapticFeedback.selectionClick();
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
    HapticFeedback.selectionClick();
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
    HapticFeedback.selectionClick();
    if (next) {
      await _prepareNotifications(context);
    }
    s.setMilestoneAlerts(next);
  }

  Future<void> _sendSampleNotification(BuildContext context) async {
    HapticFeedback.lightImpact();
    await _prepareNotifications(context);
    await UpiListenerBridge.instance.sendPreviewNotification();
    if (context.mounted) {
      AppSnackbar.success(context, 'Sample notification sent!');
    }
  }

  // ----------------------------------------- Past Bank SMS Inbox Scan

  Future<void> _scanPastBankSms(BuildContext context) async {
    if (_scanningSms) return;

    final chosenDays = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _SmsDaysPickerSheet(),
    );

    if (chosenDays == null || !context.mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!context.mounted) return;

    try {
      final readGranted = await UpiListenerBridge.instance
          .isReadSmsPermissionGranted();
      if (!readGranted) {
        final outcome = await UpiListenerBridge.instance
            .requestReadSmsPermission();
        if (outcome != SmsPermissionOutcome.granted) {
          if (outcome == SmsPermissionOutcome.permanentlyDenied) {
            await UpiListenerBridge.instance.openAppSettings();
          } else if (context.mounted) {
            AppSnackbar.warning(
              context,
              'Read SMS permission is required before scanning past bank messages.',
            );
          }
          return;
        }
      }
    } on MissingPluginException {
      if (context.mounted) {
        AppSnackbar.error(
          context,
          'Please stop the app completely and run "flutter run" once so Android registers the new SMS scanner.',
        );
      }
      return;
    }

    if (!mounted) return;
    setState(() => _scanningSms = true);

    final progressNotifier = ValueNotifier<_ScanProgress>(
      const _ScanProgress(processed: 0, total: 0, imported: 0, done: false),
    );

    if (context.mounted) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withValues(alpha: 0.55),
        builder: (_) => _ScanDialog(days: chosenDays, progress: progressNotifier),
      );
    }

    int importedCount = 0;
    String? errorMsg;

    try {
      importedCount = await UpiListenerBridge.instance.scanAndImportPastSms(
        days: chosenDays,
        onProgress: (processed, total, imported) {
          progressNotifier.value = _ScanProgress(
            processed: processed,
            total: total,
            imported: imported,
            done: total == 0 || processed >= total,
          );
        },
      );
    } on MissingPluginException {
      errorMsg =
          'Please stop the app completely and run "flutter run" once to apply native Android changes.';
    } catch (_) {
      errorMsg = 'Could not scan SMS inbox.';
    }

    progressNotifier.value = _ScanProgress(
      processed: progressNotifier.value.total,
      total: progressNotifier.value.total,
      imported: importedCount,
      done: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 320));

    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      setState(() => _scanningSms = false);
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    progressNotifier.dispose();

    if (!mounted) return;
    if (errorMsg != null) {
      AppSnackbar.error(context, errorMsg);
    } else if (importedCount > 0) {
      HapticFeedback.mediumImpact();
      AppSnackbar.success(
        context,
        'Imported $importedCount bank SMS entries from the last $chosenDays days!',
      );
    } else {
      AppSnackbar.info(
        context,
        'No new bank SMS transactions found in the last $chosenDays days.',
      );
    }
  }

  // ----------------------------------------- Auto-Tracking Source Selection

  Future<void> _confirmDisableAutoTracking(BuildContext context) async {
    final turnOff = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Turn off automatic tracking?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'New UPI payments will no longer be recorded automatically until you select an option again.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Active'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Turn Off'),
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
    HapticFeedback.selectionClick();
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
            text:
                'We only parse payment alerts from UPI & bank apps (super.money, GPay, PhonePe, Paytm, BHIM & banks) to log your expenses.',
          ),
          _TrustPoint(
            icon: Icons.visibility_off_outlined,
            text:
                'We never read or track personal messages, WhatsApp chats, contacts, or OTPs—all other notifications are completely ignored on your phone.',
          ),
          _TrustPoint(
            icon: Icons.lock_outline_rounded,
            text:
                'Android shows one standard system warning for all finance apps, but we use no other access—we never dismiss alerts, touch calls, or change phone settings.',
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
    HapticFeedback.selectionClick();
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
            text:
                'Please make sure SMS transaction alerts are active with your bank so debit & credit messages arrive properly.',
          ),
          _TrustPoint(
            icon: Icons.lock_outline_rounded,
            text:
                'Only official bank headers (like HDFCBK, SBIUPI, ICICIB) are parsed on-device. Personal chats and OTPs are completely ignored.',
          ),
          _TrustPoint(
            icon: Icons.check_circle_outline_rounded,
            text:
                'Selecting this option uses only Bank SMS and pauses Notification Access so nothing is tracked twice.',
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

  // ----------------------------------------- Delete Expenses (Range or All)

  Future<void> _openDeleteExpensesOptions(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SheetSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Delete Transactions',
                style: AppText.displayFont(fontSize: 21)),
            const SizedBox(height: 4),
            const Text(
              'Both options require your account PIN and cannot be undone.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 18),
            _SheetOption(
              icon: Icons.date_range_rounded,
              iconBg: AppColors.secondaryAccent,
              title: 'Delete for a specific date range',
              subtitle: 'Pick From & To dates (e.g. 1 Nov to 10 Nov)',
              onTap: () => Navigator.pop(ctx, 'range'),
            ),
            const SizedBox(height: 10),
            _SheetOption(
              icon: Icons.delete_forever_outlined,
              iconBg: AppColors.danger,
              iconColor: AppColors.textPrimary,
              title: 'Delete all transactions',
              titleColor: AppColors.danger,
              subtitle: 'Clears entire transaction history across all dates',
              onTap: () => Navigator.pop(ctx, 'all'),
            ),
          ],
        ),
      ),
    );

    if (choice == null || !context.mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!context.mounted) return;

    if (choice == 'range') {
      await _confirmDeleteDateRange(context);
    } else if (choice == 'all') {
      await _confirmDeleteAllExpenses(context);
    }
  }

  Future<void> _confirmDeleteDateRange(BuildContext context) async {
    final now = DateTime.now();
    final pickedRange = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: DateTimeRange(
        start: DateTime(now.year, now.month, 1),
        end: now,
      ),
      helpText: 'Select date range to delete',
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppColors.secondaryAccent,
            onPrimary: AppColors.textOnPastel,
            surface: AppColors.inputSurface,
            onSurface: AppColors.textPrimary,
          ),
        ),
        child: child!,
      ),
    );

    if (pickedRange == null || !context.mounted) return;

    final startStr =
        '${pickedRange.start.day}/${pickedRange.start.month}/${pickedRange.start.year}';
    final endStr =
        '${pickedRange.end.day}/${pickedRange.end.month}/${pickedRange.end.year}';

    final verified = await showPinVerifySheet(
      context,
      title: 'Confirm Range Deletion with PIN',
      subtitle:
          'Enter your PIN to permanently delete all entries from $startStr to $endStr.',
    );
    if (!verified || !context.mounted) return;

    try {
      final deletedCount = await ExpenseRepository.instance.deleteByDateRange(
        startDate: pickedRange.start,
        endDate: pickedRange.end,
      );
      if (context.mounted) {
        AppSnackbar.success(
          context,
          deletedCount > 0
              ? 'Deleted $deletedCount entries between $startStr and $endStr.'
              : 'No entries found between $startStr and $endStr.',
        );
      }
    } on ApiException catch (e) {
      if (context.mounted) AppSnackbar.error(context, e.message);
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, 'Could not delete entries for that range.');
      }
    }
  }

  Future<void> _confirmDeleteAllExpenses(BuildContext context) async {
    final verified = await showPinVerifySheet(
      context,
      title: 'Confirm Deletion with PIN',
      subtitle:
          'Enter your account PIN to permanently delete all transactions.',
    );
    if (!verified || !context.mounted) return;

    try {
      await ExpenseRepository.instance.clearAll();
      if (context.mounted) {
        AppSnackbar.success(context, 'All transactions deleted.');
      }
    } on ApiException catch (e) {
      if (context.mounted) AppSnackbar.error(context, e.message);
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, 'Could not delete transactions.');
      }
    }
  }

  // ----------------------------------------- Other Settings Actions

  Future<void> _toggleHideBalances(
    BuildContext context,
    AppSettings s,
    bool nextValue,
  ) async {
    HapticFeedback.selectionClick();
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
    HapticFeedback.selectionClick();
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
      builder: (sheetCtx) => _SheetSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Select Payday Date',
                style: AppText.displayFont(fontSize: 21)),
            const SizedBox(height: 4),
            const Text(
              'Day of the month your salary is credited.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 18),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 31,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemBuilder: (_, index) {
                final day = index + 1;
                final selected = day == s.payday;
                return _Pressable(
                  scale: 0.9,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.pop(sheetCtx, day);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.secondaryAccent
                          : AppColors.inputSurface,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: selected
                            ? AppColors.secondaryAccent
                            : AppColors.hairline,
                      ),
                    ),
                    child: Text(
                      '$day',
                      style: AppText.displayFont(
                        fontSize: 15,
                        letterSpacing: 0,
                        color: selected
                            ? AppColors.textOnPastel
                            : AppColors.textPrimary,
                        tabular: true,
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
    if (picked != null) {
      s.setPayday(picked);
    }
  }

  Future<TimeOfDay?> _pickTime(
    BuildContext context,
    String title,
    TimeOfDay initial,
  ) {
    return showModalBottomSheet<TimeOfDay>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _TimeWheelSheet(title: title, initial: initial),
    );
  }

  Future<void> _pickReminderTime(BuildContext context, AppSettings s) async {
    final picked = await _pickTime(context, 'Reminder time', s.reminderTime);
    if (picked != null) s.setReminderTime(picked);
  }

  Future<void> _pickQuietStart(BuildContext context, AppSettings s) async {
    final picked = await _pickTime(context, 'Quiet hours start', s.quietStart);
    if (picked != null) s.setQuietStart(picked);
  }

  Future<void> _pickQuietEnd(BuildContext context, AppSettings s) async {
    final picked = await _pickTime(context, 'Quiet hours end', s.quietEnd);
    if (picked != null) s.setQuietEnd(picked);
  }

  Future<void> _confirmResetSettings(
    BuildContext context,
    AppSettings s,
  ) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Reset settings to defaults?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'All display, calendar, notification, and privacy settings will return to their default values.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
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

  String _toneDescription(NotificationTone tone) {
    switch (tone) {
      case NotificationTone.playful:
        return 'Witty roommate vibe ("Caught that Swiggy order")';
      case NotificationTone.friendly:
        return 'Warm & supportive ("Logged ₹240 at Swiggy under Food")';
      case NotificationTone.direct:
        return 'Crisp & minimal ("₹240 · Swiggy (Food)")';
    }
  }

  // =========================================================================
  //  UI
  // =========================================================================

  Widget _buildTopBar(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final canPop = Navigator.of(context).canPop();

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ValueListenableBuilder<double>(
        valueListenable: _offset,
        builder: (_, off, __) {
          final t = ((off - 24) / 36).clamp(0.0, 1.0);
          return ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: 0.01 + 26 * t,
                sigmaY: 0.01 + 26 * t,
              ),
              child: Container(
                height: topPad + 52,
                padding: EdgeInsets.only(top: topPad),
                decoration: BoxDecoration(
                  color: AppColors.background.withValues(alpha: 0.72 * t),
                  border: Border(
                    bottom: BorderSide(
                      color: AppColors.hairline.withValues(alpha: t),
                    ),
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Opacity(
                      opacity: t,
                      child: Text(
                        'Settings',
                        style: AppText.displayFont(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    if (canPop)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 14),
                          child: _Pressable(
                            scale: 0.9,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(context).maybePop();
                            },
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppColors.inputSurface
                                    .withValues(alpha: 0.85),
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.hairline),
                              ),
                              child: const Icon(
                                Icons.chevron_left_rounded,
                                size: 26,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final topPad = MediaQuery.paddingOf(context).top + 52;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 44;
    final budgetPhrase = settings.dailyLimit != null && settings.dailyLimit! > 0
        ? settings.yourTodayBudgetPhrase(settings.dailyLimit!)
        : 'your budget for today';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          const Positioned.fill(child: _AmbientGlow()),
          Positioned.fill(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ListenableBuilder(
                  listenable: settings,
                  builder: (context, _) {
                    final anyTrackingActive = _isNotifActive || _isSmsActive;

                    return ListView(
                      controller: _scroll,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: EdgeInsets.fromLTRB(hPad, topPad, hPad, bottomPad),
                      children: [
                        // ---------------- Large title
                        _Reveal(
                          index: 0,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 18),
                            child: Text(
                              'Settings',
                              style: AppText.displayFont(
                                fontSize: 36,
                                letterSpacing: -1.2,
                              ),
                            ),
                          ),
                        ),

                        // ---------------- Hero status
                        _Reveal(
                          index: 1,
                          child: _HeroStatusCard(
                            active: anyTrackingActive,
                            title: _isNotifActive
                                ? 'UPI Auto-Tracker Active'
                                : _isSmsActive
                                    ? 'Bank SMS Auto-Read Active'
                                    : 'Auto-Tracking Inactive',
                            subtitle: anyTrackingActive
                                ? 'Payments log & sync automatically'
                                : 'Choose UPI Notifications or Bank SMS below',
                            syncing: _syncing,
                            onSync: _syncQueueNow,
                          ),
                        ),

                        // ---------------- 1. Automatic tracking
                        if (UpiListenerBridge.instance.isSupported) ...[
                          _Reveal(
                            index: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const _SectionHeader('Automatic tracking'),
                                _SourceCard(
                                  icon: Icons.notifications_active_outlined,
                                  title: 'UPI Notification Access',
                                  badge: 'RECOMMENDED',
                                  accentColor: AppColors.primaryAccent,
                                  subtitle: _isNotifActive
                                      ? 'Active • GPay, PhonePe, Paytm, super.money & banks'
                                      : 'Best accuracy. Logs all UPI payments in real time.',
                                  selected: _isNotifActive,
                                  onTap: () => _selectNotificationMode(context),
                                ),
                                const SizedBox(height: 10),
                                _SourceCard(
                                  icon: Icons.sms_outlined,
                                  title: 'Bank SMS Auto-Read',
                                  badge: 'SMS',
                                  accentColor: AppColors.secondaryAccent,
                                  subtitle: _isSmsActive
                                      ? 'Active • Reading official bank debit & credit SMS'
                                      : 'Reads official bank debit & credit SMS alerts.',
                                  selected: _isSmsActive,
                                  onTap: () => _selectSmsMode(context),
                                ),
                                const SizedBox(height: 10),
                                _Group(
                                  footer:
                                      'Only payment alerts are parsed on your device. Personal messages and OTPs are ignored.',
                                  children: [
                                    _NavTile(
                                      icon: Icons.manage_search_rounded,
                                      iconBg: AppColors.primaryAccent,
                                      title: 'Scan past bank SMS',
                                      subtitle: _scanningSms
                                          ? 'Scanning your SMS inbox on-device...'
                                          : 'Pick custom days (1–365) to import past bank SMS',
                                      trailingText:
                                          _scanningSms ? null : 'Scan',
                                      trailingColor: AppColors.primaryAccent,
                                      trailingWidget: _scanningSms
                                          ? const CupertinoActivityIndicator(
                                              radius: 9,
                                            )
                                          : null,
                                      onTap: _scanningSms
                                          ? null
                                          : () => _scanPastBankSms(context),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],

                        // ---------------- 2. Notifications & tone
                        _Reveal(
                          index: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const _SectionHeader('Notifications & tone'),
                              _Group(
                                children: [
                                  _SelectorBlock<NotificationTone>(
                                    title: 'Message Tone',
                                    caption: _toneDescription(
                                      settings.notificationTone,
                                    ),
                                    value: settings.notificationTone,
                                    options: const {
                                      NotificationTone.playful: 'Playful',
                                      NotificationTone.friendly: 'Friendly',
                                      NotificationTone.direct: 'Direct',
                                    },
                                    onChanged: (v) {
                                      HapticFeedback.selectionClick();
                                      settings.setNotificationTone(v);
                                    },
                                    extra: _TonePreview(
                                      tone: settings.notificationTone,
                                      hideAmount: settings.hideNotificationAmounts,
                                      variety: settings.notificationVariety,
                                    ),
                                  ),
                                  const _Hairline(indent: 0),
                                  _SwitchTile(
                                    icon: Icons.shuffle_rounded,
                                    iconBg: AppColors.primaryAccent,
                                    title: 'Mix it up',
                                    subtitle:
                                        'Fresh wording every time. Never the same line twice in a row',
                                    value: settings.notificationVariety,
                                    onChanged: (v) {
                                      HapticFeedback.selectionClick();
                                      settings.setNotificationVariety(v);
                                    },
                                  ),
                                  const _Hairline(),
                                  _SwitchTile(
                                    icon: Icons.bolt_rounded,
                                    iconBg: AppColors.secondaryAccent,
                                    title: 'Auto-capture expense alerts',
                                    subtitle:
                                        'Notify when a UPI or bank spend is logged',
                                    value: settings.autoCaptureNotifications,
                                    onChanged: (v) => _onToggleAutoCaptureNotif(
                                      context,
                                      settings,
                                      v,
                                    ),
                                  ),
                                  const _Hairline(),
                                  _SwitchTile(
                                    icon: Icons.warning_amber_rounded,
                                    iconBg: AppColors.warning,
                                    title: 'Budget threshold alerts',
                                    subtitle:
                                        'Warn when spend crosses % of $budgetPhrase',
                                    value: settings.budgetAlerts,
                                    onChanged: (v) => _onToggleBudgetAlerts(
                                      context,
                                      settings,
                                      v,
                                    ),
                                  ),
                                  _Expandable(
                                    visible: settings.budgetAlerts,
                                    child: Column(
                                      children: [
                                        const _Hairline(),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            16,
                                            12,
                                            16,
                                            8,
                                          ),
                                          child: Column(
                                            children: [
                                              Row(
                                                children: [
                                                  const Text(
                                                    'Alert threshold',
                                                    style: TextStyle(
                                                      color:
                                                          AppColors.textMuted,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  const Spacer(),
                                                  AnimatedSwitcher(
                                                    duration: const Duration(
                                                      milliseconds: 150,
                                                    ),
                                                    child: Text(
                                                      '${settings.alertThreshold}% used',
                                                      key: ValueKey(
                                                        settings.alertThreshold,
                                                      ),
                                                      style:
                                                          AppText.displayFont(
                                                        fontSize: 14,
                                                        letterSpacing: 0,
                                                        color: AppColors
                                                            .secondaryAccent,
                                                        tabular: true,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 6),
                                              CupertinoSlider(
                                                value: settings.alertThreshold
                                                    .toDouble(),
                                                min: 50,
                                                max: 100,
                                                divisions: 10,
                                                activeColor:
                                                    AppColors.secondaryAccent,
                                                onChanged: (v) {
                                                  final r = v.round();
                                                  if (r !=
                                                      settings
                                                          .alertThreshold) {
                                                    HapticFeedback
                                                        .selectionClick();
                                                    settings
                                                        .setAlertThreshold(r);
                                                  }
                                                },
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const _Hairline(),
                                  _SwitchTile(
                                    icon: Icons.alarm_rounded,
                                    iconBg: AppColors.primaryAccent,
                                    title: 'Daily check-in reminder',
                                    subtitle:
                                        'End-of-day wrap-up against $budgetPhrase',
                                    value: settings.dailyReminder,
                                    onChanged: (v) => _onToggleDailyReminder(
                                      context,
                                      settings,
                                      v,
                                    ),
                                  ),
                                  _Expandable(
                                    visible: settings.dailyReminder,
                                    child: Column(
                                      children: [
                                        const _Hairline(),
                                        _NavTile(
                                          icon: Icons.schedule_rounded,
                                          iconBg: AppColors.primaryAccent,
                                          title: 'Reminder time',
                                          trailingText: settings.reminderTime
                                              .format(context),
                                          onTap: () => _pickReminderTime(
                                            context,
                                            settings,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const _Hairline(),
                                  _SwitchTile(
                                    icon: Icons.emoji_events_outlined,
                                    iconBg: AppColors.tertiaryAccent,
                                    title: 'Milestone celebrations',
                                    subtitle:
                                        'Celebrate zero-spend days & tracking streaks',
                                    value: settings.milestoneAlerts,
                                    onChanged: (v) => _onToggleMilestones(
                                      context,
                                      settings,
                                      v,
                                    ),
                                  ),
                                  const _Hairline(),
                                  _SwitchTile(
                                    icon: Icons.lock_outline_rounded,
                                    iconBg: AppColors.primaryAccent,
                                    title: 'Hide amounts on lock screen',
                                    subtitle:
                                        'Mask rupee figures in system alerts',
                                    value: settings.hideNotificationAmounts,
                                    onChanged:
                                        settings.setHideNotificationAmounts,
                                  ),
                                  const _Hairline(),
                                  _SwitchTile(
                                    icon: Icons.bedtime_outlined,
                                    iconBg: AppColors.tertiaryAccent,
                                    title: 'Quiet hours',
                                    subtitle:
                                        'Silent logging (${settings.quietStart.format(context)} – ${settings.quietEnd.format(context)})',
                                    value: settings.quietHoursEnabled,
                                    onChanged: settings.setQuietHoursEnabled,
                                  ),
                                  _Expandable(
                                    visible: settings.quietHoursEnabled,
                                    child: Column(
                                      children: [
                                        const _Hairline(),
                                        _NavTile(
                                          icon: Icons.nights_stay_outlined,
                                          iconBg: AppColors.tertiaryAccent,
                                          title: 'Quiet hours start',
                                          trailingText: settings.quietStart
                                              .format(context),
                                          onTap: () => _pickQuietStart(
                                            context,
                                            settings,
                                          ),
                                        ),
                                        const _Hairline(),
                                        _NavTile(
                                          icon: Icons.wb_sunny_outlined,
                                          iconBg: AppColors.tertiaryAccent,
                                          title: 'Quiet hours end',
                                          trailingText:
                                              settings.quietEnd.format(context),
                                          onTap: () => _pickQuietEnd(
                                            context,
                                            settings,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (UpiListenerBridge
                                      .instance.isSupported) ...[
                                    const _Hairline(),
                                    _NavTile(
                                      icon: Icons.send_outlined,
                                      iconBg: AppColors.secondaryAccent,
                                      title: 'Preview notification',
                                      subtitle:
                                          'Test current tone & lock-screen privacy',
                                      trailingText: 'Test',
                                      trailingColor: AppColors.primaryAccent,
                                      onTap: () =>
                                          _sendSampleNotification(context),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),

                        // ---------------- 3. Display & privacy
                        _Reveal(
                          index: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const _SectionHeader('Display & privacy'),
                              _Group(
                                children: [
                                  _SwitchTile(
                                    icon: Icons.visibility_off_outlined,
                                    iconBg: AppColors.tertiaryAccent,
                                    title: 'Hide balances by default',
                                    subtitle:
                                        'Masks amounts until tapped (PIN required)',
                                    value: settings.hideBalances,
                                    onChanged: (v) => _toggleHideBalances(
                                      context,
                                      settings,
                                      v,
                                    ),
                                  ),
                                  const _Hairline(indent: 0),
                                  _SelectorBlock<GroupingStyle>(
                                    title: 'Number Format',
                                    value: settings.grouping,
                                    trailing: AnimatedSwitcher(
                                      duration:
                                          const Duration(milliseconds: 200),
                                      child: Text(
                                        settings.money(1234567),
                                        key: ValueKey(settings.money(1234567)),
                                        style: AppText.displayFont(
                                          fontSize: 15,
                                          letterSpacing: -0.2,
                                          color: AppColors.secondaryAccent,
                                          tabular: true,
                                        ),
                                      ),
                                    ),
                                    options: const {
                                      GroupingStyle.auto: 'Auto',
                                      GroupingStyle.indian: 'Indian',
                                      GroupingStyle.international: 'Intl',
                                    },
                                    onChanged: (v) {
                                      HapticFeedback.selectionClick();
                                      settings.setGrouping(v);
                                    },
                                  ),
                                  const _Hairline(indent: 0),
                                  _NavTile(
                                    icon: Icons.currency_rupee_rounded,
                                    iconBg: AppColors.primaryAccent,
                                    title: 'Currency',
                                    subtitle: 'Updated inside Edit Baseline',
                                    trailingText: settings.currency,
                                    showChevron: false,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // ---------------- 4. Salary cycle & calendar
                        _Reveal(
                          index: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const _SectionHeader('Salary cycle & calendar'),
                              _Group(
                                children: [
                                  _NavTile(
                                    icon: Icons.event_repeat_rounded,
                                    iconBg: AppColors.secondaryAccent,
                                    title: 'Payday date',
                                    subtitle: 'Monthly salary credit day',
                                    trailingText:
                                        '${_ordinalDay(settings.payday)} of month',
                                    onTap: () => _pickPayday(context, settings),
                                  ),
                                  const _Hairline(indent: 0),
                                  _SelectorBlock<WeekStart>(
                                    title: 'Week Starts On',
                                    value: settings.weekStart,
                                    options: const {
                                      WeekStart.monday: 'Monday',
                                      WeekStart.sunday: 'Sunday',
                                      WeekStart.saturday: 'Saturday',
                                    },
                                    onChanged: (v) {
                                      HapticFeedback.selectionClick();
                                      settings.setWeekStart(v);
                                    },
                                  ),
                                  const _Hairline(indent: 0),
                                  _SelectorBlock<CalendarView>(
                                    title: 'Default Calendar View',
                                    value: settings.defaultCalendarView,
                                    options: const {
                                      CalendarView.week: 'Week',
                                      CalendarView.month: 'Month',
                                    },
                                    onChanged: (v) {
                                      HapticFeedback.selectionClick();
                                      settings.setDefaultCalendarView(v);
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // ---------------- 5. Security
                        _Reveal(
                          index: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const _SectionHeader('Security'),
                              _Group(
                                children: [
                                  _SwitchTile(
                                    icon: Icons.pin_outlined,
                                    iconBg: AppColors.secondaryAccent,
                                    title: 'App PIN lock',
                                    subtitle:
                                        'Require your account PIN when opening the app',
                                    value: settings.appLock,
                                    onChanged: (v) =>
                                        _toggleAppLock(context, settings, v),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // ---------------- 6. Data & reset
                        _Reveal(
                          index: 7,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const _SectionHeader('Data & reset'),
                              _Group(
                                children: [
                                  _NavTile(
                                    icon: Icons.upload_file_rounded,
                                    iconBg: AppColors.primaryAccent,
                                    title: 'Import bank statement',
                                    subtitle:
                                        'Upload PDF, CSV, or Excel past transactions',
                                    onTap: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const StatementImportScreen(),
                                      ),
                                    ),
                                  ),
                                  const _Hairline(),
                                  _NavTile(
                                    icon: Icons.restore_rounded,
                                    iconBg: AppColors.tertiaryAccent,
                                    title: 'Reset settings to defaults',
                                    subtitle:
                                        'Restore preferences to initial values',
                                    onTap: () => _confirmResetSettings(
                                      context,
                                      settings,
                                    ),
                                  ),
                                  const _Hairline(),
                                  _NavTile(
                                    icon: Icons.delete_outline_rounded,
                                    iconBg: AppColors.danger,
                                    iconColor: AppColors.textPrimary,
                                    title: 'Delete expenses',
                                    titleColor: AppColors.danger,
                                    subtitle:
                                        'Delete by date range or clear all (PIN required)',
                                    onTap: () =>
                                        _openDeleteExpensesOptions(context),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // ---------------- 7. About
                        _Reveal(
                          index: 8,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: const [
                              _SectionHeader('About'),
                              _Group(
                                children: [
                                  _NavTile(
                                    icon: Icons.info_outline_rounded,
                                    iconBg: AppColors.primaryAccent,
                                    title: 'Version',
                                    trailingText: '1.0.0',
                                    showChevron: false,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          _buildTopBar(context),
        ],
      ),
    );
  }
}

// ===========================================================================
//  AMBIENT BACKGROUND, MOTION HELPERS
// ===========================================================================

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow();

  Widget _glow(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -180,
            right: -150,
            child: _glow(400, AppColors.primaryAccent.withValues(alpha: 0.11)),
          ),
          Positioned(
            top: 460,
            left: -220,
            child: _glow(380, AppColors.tertiaryAccent.withValues(alpha: 0.07)),
          ),
        ],
      ),
    );
  }
}

/// Staggered fade + slide-up entrance.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOut,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.035),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: 30 + widget.index * 60), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

/// Subtle press-scale feedback (no ink, no splash).
class _Pressable extends StatefulWidget {
  const _Pressable({required this.child, this.onTap, this.scale = 0.975});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap == null) return;
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _Expandable extends StatelessWidget {
  const _Expandable({required this.visible, required this.child});
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: visible
            ? child
            : const SizedBox(width: double.infinity, height: 0),
      ),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color, required this.animate});
  final Color color;
  final bool animate;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 18,
      height: 18,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = _c.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              if (widget.animate)
                Container(
                  width: 8 + 10 * t,
                  height: 8 + 10 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: 0.4 * (1 - t)),
                  ),
                ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ===========================================================================
//  HERO STATUS CARD
// ===========================================================================

class _HeroStatusCard extends StatelessWidget {
  const _HeroStatusCard({
    required this.active,
    required this.title,
    required this.subtitle,
    required this.syncing,
    required this.onSync,
  });

  final bool active;
  final String title;
  final String subtitle;
  final bool syncing;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final colors =
        active ? AppColors.mintCardGradient : AppColors.voltCardGradient;
    final fg = AppColors.textOnPastel;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.22),
            blurRadius: 34,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
          child: Stack(
            children: [
              // Soft specular highlight
              Positioned(
                top: -70,
                right: -50,
                child: IgnorePointer(
                  child: Container(
                    width: 200,
                    height: 200,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          Colors.white.withValues(alpha: 0.38),
                          Colors.white.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: fg.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            transitionBuilder: (c, a) => ScaleTransition(
                              scale: a,
                              child: FadeTransition(opacity: a, child: c),
                            ),
                            child: Icon(
                              active
                                  ? Icons.verified_user_rounded
                                  : Icons.notifications_active_outlined,
                              key: ValueKey(active),
                              color: fg,
                              size: 24,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 250),
                                layoutBuilder: (current, previous) => Stack(
                                  alignment: Alignment.centerLeft,
                                  children: [...previous, ?current],
                                ),
                                child: Text(
                                  title,
                                  key: ValueKey(title),
                                  style: AppText.displayFont(
                                    fontSize: 17,
                                    letterSpacing: -0.4,
                                    color: fg,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                subtitle,
                                style: TextStyle(
                                  color: fg.withValues(alpha: 0.72),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
                          decoration: BoxDecoration(
                            color: fg.withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _PulseDot(
                                color: active
                                    ? const Color(0xFF16A34A)
                                    : fg.withValues(alpha: 0.5),
                                animate: active,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                active ? 'LIVE' : 'PAUSED',
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.9,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        _Pressable(
                          scale: 0.94,
                          onTap: syncing ? null : onSync,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: fg,
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (syncing)
                                  const CupertinoActivityIndicator(
                                    radius: 7.5,
                                    color: Colors.white,
                                  )
                                else
                                  Icon(
                                    Icons.sync_rounded,
                                    size: 17,
                                    color: active
                                        ? AppColors.primaryAccent
                                        : AppColors.secondaryAccent,
                                  ),
                                const SizedBox(width: 7),
                                Text(
                                  syncing ? 'Syncing' : 'Sync now',
                                  style: TextStyle(
                                    color: active
                                        ? AppColors.primaryAccent
                                        : AppColors.secondaryAccent,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
//  SOURCE SELECTION CARD
// ===========================================================================

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final stateColor = selected ? AppColors.success : accentColor;

    return _Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: selected
              ? Color.alphaBlend(
                  accentColor.withValues(alpha: 0.10),
                  AppColors.inputSurface,
                )
              : AppColors.inputSurface,
          border: Border.all(
            color: selected
                ? accentColor.withValues(alpha: 0.65)
                : AppColors.hairline,
            width: selected ? 1.4 : 1,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(
                color: accentColor.withValues(alpha: 0.16),
                blurRadius: 26,
                offset: const Offset(0, 10),
              ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(icon, color: accentColor, size: 23),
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
                        style: AppText.displayFont(
                          fontSize: 15.5,
                          letterSpacing: -0.3,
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
                          ),
                          child: Text(
                            badge!,
                            style: TextStyle(
                              color: accentColor,
                              fontSize: 9.5,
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
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: stateColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: selected
                        ? Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: stateColor,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Text(
                    selected ? 'Active' : 'Select',
                    style: TextStyle(
                      color: stateColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
//  iOS INSET-GROUPED PRIMITIVES
// ===========================================================================

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 28, 8, 10),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          color: AppColors.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.9,
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children, this.footer});
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.inputSurface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.hairline),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(21),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 0),
            child: Text(
              footer!,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
      ],
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline({this.indent = 58});
  final double indent;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.5,
      indent: indent,
      color: AppColors.hairline,
    );
  }
}

class _IconSquare extends StatelessWidget {
  const _IconSquare({
    required this.icon,
    required this.bg,
    this.fg = AppColors.textOnPastel,
  });

  final IconData icon;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(bg, Colors.white, 0.22)!, bg],
        ),
      ),
      child: Icon(icon, size: 18, color: fg),
    );
  }
}

/// Base row with iOS-style press highlight (no Ink, no splash).
class _Tile extends StatefulWidget {
  const _Tile({
    required this.leading,
    required this.title,
    this.titleColor = AppColors.textPrimary,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final Color titleColor;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap == null) return;
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        color: _down ? Colors.white.withValues(alpha: 0.06) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            widget.leading,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: TextStyle(
                      color: widget.titleColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle!,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.trailing != null) ...[
              const SizedBox(width: 10),
              widget.trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final IconData icon;
  final Color iconBg;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return _Tile(
      leading: _IconSquare(icon: icon, bg: iconBg),
      title: title,
      subtitle: subtitle,
      onTap: () => onChanged(!value),
      trailing: CupertinoSwitch(
        value: value,
        activeTrackColor: AppColors.primaryAccent,
        onChanged: onChanged,
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.iconBg,
    required this.title,
    this.iconColor = AppColors.textOnPastel,
    this.titleColor = AppColors.textPrimary,
    this.subtitle,
    this.trailingText,
    this.trailingColor = AppColors.textMuted,
    this.trailingWidget,
    this.onTap,
    this.showChevron = true,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final Color titleColor;
  final String? subtitle;
  final String? trailingText;
  final Color trailingColor;
  final Widget? trailingWidget;
  final VoidCallback? onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final hasTrailing = trailingText != null ||
        trailingWidget != null ||
        (showChevron && onTap != null);

    return _Tile(
      leading: _IconSquare(icon: icon, bg: iconBg, fg: iconColor),
      title: title,
      titleColor: titleColor,
      subtitle: subtitle,
      onTap: onTap,
      trailing: hasTrailing
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?trailingWidget,
                if (trailingText != null)
                  Text(
                    trailingText!,
                    style: TextStyle(
                      color: trailingColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (showChevron && onTap != null) ...[
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.textMuted,
                  ),
                ],
              ],
            )
          : null,
    );
  }
}

// ===========================================================================
//  SEGMENTED CONTROL + SELECTOR BLOCK + NOTIFICATION PREVIEW
// ===========================================================================

class _SlidingSegmented<T> extends StatelessWidget {
  const _SlidingSegmented({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final keys = options.keys.toList();
    final idx = keys.indexOf(value);
    final index = idx < 0 ? 0 : idx;
    final n = keys.length;
    final dx = n <= 1 ? 0.0 : -1 + 2 * index / (n - 1);

    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment(dx, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / n,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.secondaryAccent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.secondaryAccent.withValues(alpha: 0.25),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final key in keys)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(key),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        style: TextStyle(
                          color: key == value
                              ? AppColors.textOnPastel
                              : AppColors.textMuted,
                          fontSize: 13,
                          fontWeight:
                              key == value ? FontWeight.w700 : FontWeight.w500,
                        ),
                        child: Text(
                          options[key]!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SelectorBlock<T> extends StatelessWidget {
  const _SelectorBlock({
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.caption,
    this.trailing,
    this.extra,
  });

  final String title;
  final String? caption;
  final Widget? trailing;
  final Widget? extra;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          if (caption != null) ...[
            const SizedBox(height: 3),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topLeft,
                children: [...previous, ?current],
              ),
              child: Text(
                caption!,
                key: ValueKey(caption),
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          _SlidingSegmented<T>(
            value: value,
            options: options,
            onChanged: onChanged,
          ),
          if (extra != null) ...[const SizedBox(height: 12), extra!],
        ],
      ),
    );
  }
}

/// Interactive preview: pick an event type and shuffle to see how each tone
/// words it. Uses the same message bank as the real notifications.
class _TonePreview extends StatefulWidget {
  const _TonePreview({
    required this.tone,
    required this.hideAmount,
    required this.variety,
  });

  final NotificationTone tone;
  final bool hideAmount;
  final bool variety;

  @override
  State<_TonePreview> createState() => _TonePreviewState();
}

class _PreviewScenario {
  const _PreviewScenario(this.label, this.icon, this.title, this.event);
  final String label;
  final IconData icon;
  final String title;
  final NotifEvent event;
}

class _TonePreviewState extends State<_TonePreview> {
  static const _scenarios = <_PreviewScenario>[
    _PreviewScenario(
      'Spend',
      Icons.shopping_bag_outlined,
      'EXPENSE LOGGED',
      NotifEvent.spend,
    ),
    _PreviewScenario(
      'Big spend',
      Icons.trending_up_rounded,
      'BIG SPEND',
      NotifEvent.spend,
    ),
    _PreviewScenario(
      'Late night',
      Icons.nightlight_outlined,
      'EXPENSE LOGGED',
      NotifEvent.spend,
    ),
    _PreviewScenario(
      'Budget alert',
      Icons.warning_amber_rounded,
      'BUDGET ALERT',
      NotifEvent.budgetAlert,
    ),
    _PreviewScenario(
      'Over budget',
      Icons.error_outline_rounded,
      'OVER BUDGET',
      NotifEvent.overBudget,
    ),
    _PreviewScenario(
      'Reminder',
      Icons.alarm_rounded,
      'DAILY CHECK-IN',
      NotifEvent.dailyReminder,
    ),
    _PreviewScenario(
      'Zero-spend',
      Icons.emoji_events_outlined,
      'MILESTONE',
      NotifEvent.zeroSpend,
    ),
    _PreviewScenario(
      'Streak',
      Icons.local_fire_department_outlined,
      'STREAK',
      NotifEvent.streak,
    ),
    _PreviewScenario(
      'Income',
      Icons.south_west_rounded,
      'MONEY IN',
      NotifEvent.income,
    ),
  ];

  static const _samples = <(String, String)>[
    ('Swiggy', 'Food & Drink'),
    ('Uber', 'Transport'),
    ('Amazon', 'Shopping'),
    ('Netflix', 'Entertainment'),
    ('BigBasket', 'Groceries'),
    ('Electricity Board', 'Bills'),
    ('Apollo Pharmacy', 'Health'),
  ];

  int _scenario = 0;
  int _seed = 1;
  int _sample = 0;

  NotifContext _context(_PreviewScenario sc) {
    final (merchant, category) = _samples[_sample % _samples.length];
    switch (sc.label) {
      case 'Big spend':
        return NotifContext(
          merchant: merchant,
          category: category,
          amount: 650,
          remaining: 350,
          spent: 650,
          limit: 1000,
          spendCount: 3,
          hour: 14,
        );
      case 'Late night':
        return NotifContext(
          merchant: merchant,
          category: category,
          amount: 240,
          remaining: 120,
          spent: 880,
          limit: 1000,
          spendCount: 5,
          hour: 1,
        );
      case 'Budget alert':
        return const NotifContext(
          amount: 0,
          remaining: 200,
          spent: 800,
          limit: 1000,
          thresholdPct: 80,
          hour: 18,
        );
      case 'Over budget':
        return const NotifContext(
          remaining: 0,
          spent: 1180,
          limit: 1000,
          hour: 20,
        );
      case 'Reminder':
        return const NotifContext(
          remaining: 310,
          spent: 690,
          limit: 1000,
          hour: 21,
        );
      case 'Zero-spend':
        return const NotifContext(remaining: 1000, spent: 0, limit: 1000);
      case 'Streak':
        return const NotifContext(streakDays: 7);
      case 'Income':
        return const NotifContext(merchant: 'Acme Corp', amount: 42000);
      default:
        return NotifContext(
          merchant: merchant,
          category: category,
          amount: 240,
          remaining: 760,
          spent: 240,
          limit: 1000,
          spendCount: 2,
          hour: 13,
        );
    }
  }

  String _textFor(int seed) {
    final sc = _scenarios[_scenario];
    return NotificationMessageBank.instance.compose(
      sc.event,
      _context(sc),
      tone: widget.tone,
      hideAmounts: widget.hideAmount,
      variety: widget.variety,
      money: AppSettings.instance.money,
      remember: false,
      seed: seed,
    );
  }

  void _shuffle() {
    HapticFeedback.selectionClick();
    final current = _textFor(_seed);
    var next = _seed;
    for (var i = 0; i < 12; i++) {
      next = _seed + 1 + i * 7;
      _sample = (_sample + 1) % _samples.length;
      if (_textFor(next) != current) break;
    }
    setState(() => _seed = next);
  }

  void _select(int i) {
    if (i == _scenario) return;
    HapticFeedback.selectionClick();
    setState(() {
      _scenario = i;
      _seed += 3;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sc = _scenarios[_scenario];
    final text = _textFor(_seed);
    final count = NotificationMessageBank.instance.variantCount(widget.tone);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.elevatedSurface.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: AppColors.mintCardGradient,
                  ),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    sc.icon,
                    key: ValueKey(sc.label),
                    size: 19,
                    color: AppColors.textOnPastel,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          sc.title,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'now',
                          style: TextStyle(
                            color: AppColors.textMuted.withValues(alpha: 0.8),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topLeft,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topLeft,
                          children: [...previous, ?current],
                        ),
                        child: Text(
                          text,
                          key: ValueKey('$_scenario-$text'),
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              for (var i = 0; i < _scenarios.length; i++) ...[
                _Pressable(
                  scale: 0.93,
                  onTap: () => _select(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: i == _scenario
                          ? AppColors.secondaryAccent
                          : AppColors.background,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: i == _scenario
                            ? AppColors.secondaryAccent
                            : AppColors.hairline,
                      ),
                    ),
                    child: Text(
                      _scenarios[i].label,
                      style: TextStyle(
                        color: i == _scenario
                            ? AppColors.textOnPastel
                            : AppColors.textMuted,
                        fontSize: 11.5,
                        fontWeight:
                            i == _scenario ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                widget.variety
                    ? '$count message styles in ${widget.tone.name}'
                    : 'Classic mode: one message per event',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                ),
              ),
            ),
            if (widget.variety)
              _Pressable(
                scale: 0.93,
                onTap: _shuffle,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.primaryAccent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.shuffle_rounded,
                        size: 14,
                        color: AppColors.primaryAccent,
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Another one',
                        style: TextStyle(
                          color: AppColors.primaryAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ===========================================================================
//  SHEETS & DIALOGS
// ===========================================================================

/// iOS-style bottom sheet surface: top-rounded, frosted, grab handle.
class _SheetSurface extends StatelessWidget {
  const _SheetSurface({
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(22, 10, 22, 16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0xF0181A22),
            border: Border(top: BorderSide(color: AppColors.glassBorder)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: padding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppColors.sheetHandle,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetOption extends StatelessWidget {
  const _SheetOption({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconColor = AppColors.textOnPastel,
    this.titleColor = AppColors.textPrimary,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final Color titleColor;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.inputSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          children: [
            _IconSquare(icon: icon, bg: iconBg, fg: iconColor),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: titleColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textMuted,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Pressable(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color, Color.lerp(color, Colors.black, 0.14)!],
          ),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.28),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: AppColors.textOnPastel,
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
      ),
    );
  }
}

class _ScanProgress {
  const _ScanProgress({
    required this.processed,
    required this.total,
    required this.imported,
    required this.done,
  });

  final int processed;
  final int total;
  final int imported;
  final bool done;
}

/// Frosted progress dialog with a live ring.
class _ScanDialog extends StatelessWidget {
  const _ScanDialog({required this.days, required this.progress});
  final int days;
  final ValueNotifier<_ScanProgress> progress;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 44),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 26),
              decoration: BoxDecoration(
                color: const Color(0xF2181A22),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: ValueListenableBuilder<_ScanProgress>(
                valueListenable: progress,
                builder: (_, prog, __) {
                  final pct = prog.total > 0
                      ? ((prog.processed / prog.total) * 100)
                          .round()
                          .clamp(0, 100)
                      : (prog.done ? 100 : 0);
                  final double? ratio = prog.total > 0
                      ? (prog.processed / prog.total).clamp(0.0, 1.0)
                      : (prog.done ? 1.0 : null);

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 112,
                        height: 112,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: 112,
                              height: 112,
                              child: CircularProgressIndicator(
                                value: ratio,
                                strokeWidth: 7,
                                strokeCap: StrokeCap.round,
                                backgroundColor: AppColors.elevatedSurface,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppColors.secondaryAccent,
                                ),
                              ),
                            ),
                            Text(
                              '$pct%',
                              style: AppText.displayFont(
                                fontSize: 26,
                                letterSpacing: -0.8,
                                tabular: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        'Scanning Last $days Days',
                        style: AppText.displayFont(fontSize: 18),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        prog.total > 0
                            ? 'Reading ${prog.processed} of ${prog.total} bank SMS'
                            : 'Searching SMS inbox...',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                        ),
                      ),
                      if (prog.imported > 0) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.success.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${prog.imported} imported',
                            style: const TextStyle(
                              color: AppColors.success,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SmsDaysPickerSheet extends StatefulWidget {
  const _SmsDaysPickerSheet();

  @override
  State<_SmsDaysPickerSheet> createState() => _SmsDaysPickerSheetState();
}

class _SmsDaysPickerSheetState extends State<_SmsDaysPickerSheet> {
  final _customCtrl = TextEditingController(text: '30');
  int _selectedPreset = 30;

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  void _pickPreset(int days) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedPreset = days;
      _customCtrl.text = '$days';
    });
  }

  void _submit() {
    final parsed = int.tryParse(_customCtrl.text.trim());
    if (parsed == null || parsed < 1 || parsed > 365) {
      AppSnackbar.warning(context, 'Enter a number of days between 1 and 365.');
      return;
    }
    FocusScope.of(context).unfocus();
    Navigator.pop(context, parsed);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: _SheetSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Scan Past Bank SMS',
                style: AppText.displayFont(fontSize: 21)),
            const SizedBox(height: 6),
            const Text(
              'Requires Read SMS permission. Parses only official bank debit, credit, and ATM withdrawal SMS on-device and skips duplicates automatically.',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final d in const [7, 15, 30, 60, 90])
                  _Pressable(
                    scale: 0.93,
                    onTap: () => _pickPreset(d),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: _selectedPreset == d
                            ? AppColors.secondaryAccent
                            : AppColors.inputSurface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _selectedPreset == d
                              ? AppColors.secondaryAccent
                              : AppColors.hairline,
                        ),
                      ),
                      child: Text(
                        '$d days',
                        style: TextStyle(
                          color: _selectedPreset == d
                              ? AppColors.textOnPastel
                              : AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _customCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              cursorColor: AppColors.secondaryAccent,
              onChanged: (v) {
                final n = int.tryParse(v);
                setState(() => _selectedPreset = n ?? -1);
              },
              style: AppText.displayFont(
                fontSize: 20,
                color: AppColors.secondaryAccent,
                tabular: true,
              ),
              decoration: InputDecoration(
                labelText: 'Custom number of days (1 – 365)',
                labelStyle: const TextStyle(color: AppColors.textMuted),
                suffixText: 'days',
                suffixStyle: const TextStyle(color: AppColors.textMuted),
                filled: true,
                fillColor: AppColors.inputSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                    color: AppColors.secondaryAccent.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            _PrimaryButton(
              label: 'Allow & Start Scan',
              color: AppColors.secondaryAccent,
              onTap: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeWheelSheet extends StatefulWidget {
  const _TimeWheelSheet({required this.title, required this.initial});
  final String title;
  final TimeOfDay initial;

  @override
  State<_TimeWheelSheet> createState() => _TimeWheelSheetState();
}

class _TimeWheelSheetState extends State<_TimeWheelSheet> {
  late DateTime _value = DateTime(
    2000,
    1,
    1,
    widget.initial.hour,
    widget.initial.minute,
  );

  @override
  Widget build(BuildContext context) {
    return _SheetSurface(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text(
                  'Cancel',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: AppText.displayFont(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(
                  context,
                  TimeOfDay(hour: _value.hour, minute: _value.minute),
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(
                    color: AppColors.secondaryAccent,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(
            height: 216,
            child: CupertinoTheme(
              data: const CupertinoThemeData(
                brightness: Brightness.dark,
                textTheme: CupertinoTextThemeData(
                  dateTimePickerTextStyle: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 22,
                  ),
                ),
              ),
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                initialDateTime: _value,
                use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
                onDateTimeChanged: (d) {
                  HapticFeedback.selectionClick();
                  _value = d;
                },
              ),
            ),
          ),
        ],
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
    return _SheetSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: accentColor.withValues(alpha: 0.4)),
                  boxShadow: [
                    BoxShadow(
                      color: accentColor.withValues(alpha: 0.2),
                      blurRadius: 20,
                    ),
                  ],
                ),
                child: Icon(icon, color: accentColor, size: 24),
              ),
              const SizedBox(width: 14),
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
                    Text(title, style: AppText.displayFont(fontSize: 20)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.inputSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Column(
              children: [
                for (var i = 0; i < points.length; i++) ...[
                  if (i > 0) const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(points[i].icon, size: 16, color: accentColor),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            points[i].text,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              height: 1.42,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 22),
          _PrimaryButton(
            label: primaryLabel,
            color: accentColor,
            onTap: () {
              HapticFeedback.mediumImpact();
              onPrimary();
            },
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'Not Now',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}