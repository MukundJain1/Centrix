import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../auth/data/auth_repository.dart';
import '../auth/widgets/pin_verify_sheet.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
import '../settings/app_settings.dart';
import 'vault_models.dart';
import 'vault_repository.dart';

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key, required this.dailyLimit});

  final double dailyLimit;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen>
    with TickerProviderStateMixin {
  late final AnimationController _cardController;
  late final AnimationController _receiptController;
  late final AnimationController _stampController;

  double _dragAngleY = 0.0;
  bool _vaultOpen = true;

  static const _months = [
    'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
    'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
  ];

  static const Map<String, IconData> _goalIcons = {
    'house': Icons.home_work_outlined,
    'car': Icons.directions_car_filled_outlined,
    'emergency': Icons.shield_outlined,
    'vacation': Icons.flight_takeoff_rounded,
    'gadget': Icons.devices_other_rounded,
    'savings': Icons.savings_outlined,
  };

  @override
  void initState() {
    super.initState();

    _cardController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _receiptController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _stampController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );

    VaultRepository.instance.load();
    _runVaultSequence();
  }

  Future<void> _runVaultSequence() async {
    _dragAngleY = 0.0;
    _cardController.forward(from: 0);
    await Future.delayed(const Duration(milliseconds: 260));
    if (!mounted) return;
    await _receiptController.forward(from: 0);
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    await _stampController.forward(from: 0);
  }

  void _toggleVaultDoor() {
    HapticFeedback.lightImpact();
    setState(() => _vaultOpen = !_vaultOpen);
    if (_vaultOpen) {
      _runVaultSequence();
    } else {
      _stampController.reverse();
      _receiptController.reverse();
    }
  }

  @override
  void dispose() {
    _cardController.dispose();
    _receiptController.dispose();
    _stampController.dispose();
    super.dispose();
  }

  IconData _iconForGoal(String key) =>
      _goalIcons[key] ?? Icons.savings_outlined;

  Future<void> _openCreateGoalSheet() async {
    final titleCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    String goalType = 'car';
    String iconKey = 'car';
    String colorHex = '#22D0B4';
    DateTime? targetDate;
    bool pinLocked = false;
    bool saving = false;

    const templates = [
      ('house', 'Dream Home', 'house', '#FFD54F'),
      ('car', 'New Car / Bike', 'car', '#4FC3F7'),
      ('emergency', 'Emergency Shield', 'emergency', '#22D0B4'),
      ('vacation', 'Vacation', 'vacation', '#FF7043'),
      ('gadget', 'Tech & Gadgets', 'gadget', '#9B7EDE'),
      ('custom', 'Custom Goal', 'savings', '#66BB6A'),
    ];

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final s = AppSettings.instance;

          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.92,
              ),
              decoration: const BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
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
                      const SizedBox(height: 16),
                      const Text(
                        'Create Savings Goal',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Give every saved rupee a real target to work toward.',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final t in templates)
                            ChoiceChip(
                              avatar: Icon(
                                _iconForGoal(t.$3),
                                size: 15,
                                color: goalType == t.$1
                                    ? AppColors.background
                                    : ExpenseCategories.colorFromHex(t.$4),
                              ),
                              label: Text(t.$2),
                              selected: goalType == t.$1,
                              showCheckmark: false,
                              onSelected: (_) {
                                setSheetState(() {
                                  goalType = t.$1;
                                  iconKey = t.$3;
                                  colorHex = t.$4;
                                  if (titleCtrl.text.trim().isEmpty &&
                                      t.$1 != 'custom') {
                                    titleCtrl.text = t.$2;
                                  }
                                });
                              },
                              backgroundColor: AppColors.inputSurface,
                              selectedColor: AppColors.primaryAccent,
                              labelStyle: TextStyle(
                                color: goalType == t.$1
                                    ? AppColors.background
                                    : AppColors.textPrimary,
                                fontWeight: goalType == t.$1
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                fontSize: 12.5,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: titleCtrl,
                        textCapitalization: TextCapitalization.words,
                        style: const TextStyle(color: AppColors.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Goal name (e.g. Royal Enfield, Home Fund)',
                          hintStyle:
                              const TextStyle(color: AppColors.textMuted),
                          filled: true,
                          fillColor: AppColors.inputSurface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: targetCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(
                          color: AppColors.primaryAccent,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: InputDecoration(
                          prefixText: '${s.currency} ',
                          prefixStyle: const TextStyle(
                            color: AppColors.primaryAccent,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                          hintText: 'Target amount (e.g. 150000)',
                          hintStyle: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 14,
                          ),
                          filled: true,
                          fillColor: AppColors.inputSurface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate:
                                now.add(const Duration(days: 180)),
                            firstDate: now.add(const Duration(days: 1)),
                            lastDate: DateTime(now.year + 15),
                            builder: (dCtx, child) => Theme(
                              data: Theme.of(dCtx).copyWith(
                                colorScheme: const ColorScheme.dark(
                                  primary: AppColors.primaryAccent,
                                  surface: AppColors.inputSurface,
                                ),
                              ),
                              child: child!,
                            ),
                          );
                          if (picked != null) {
                            setSheetState(() => targetDate = picked);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.inputSurface,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.event_available_rounded,
                                size: 18,
                                color: AppColors.secondaryAccent,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  targetDate == null
                                      ? 'Target date (optional — computes daily pace)'
                                      : 'Target: ${targetDate!.day}/${targetDate!.month}/${targetDate!.year}',
                                  style: TextStyle(
                                    color: targetDate == null
                                        ? AppColors.textMuted
                                        : AppColors.textPrimary,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.inputSurface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: SwitchListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 14),
                          activeThumbColor: AppColors.background,
                          activeTrackColor: AppColors.primaryAccent,
                          title: const Text(
                            'PIN-Lock withdrawals',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            'Require your account PIN before taking money out of this goal.',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11.5,
                            ),
                          ),
                          value: pinLocked,
                          onChanged: (v) => setSheetState(() => pinLocked = v),
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 50,
                        child: ElevatedButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  final title = titleCtrl.text.trim();
                                  final target = double.tryParse(
                                    targetCtrl.text.trim().replaceAll(',', ''),
                                  );
                                  if (title.isEmpty ||
                                      target == null ||
                                      target <= 0) {
                                    AppSnackbar.warning(
                                      context,
                                      'Enter a goal name and target amount.',
                                    );
                                    return;
                                  }
                                  setSheetState(() => saving = true);
                                  try {
                                    await VaultRepository.instance.createGoal(
                                      title: title,
                                      goalType: goalType,
                                      iconKey: iconKey,
                                      colorHex: colorHex,
                                      targetAmount: target,
                                      targetDate: targetDate,
                                      pinLocked: pinLocked,
                                    );
                                    if (!ctx.mounted) return;
                                    Navigator.pop(ctx);
                                    if (mounted) {
                                      HapticFeedback.mediumImpact();
                                      AppSnackbar.success(
                                        context,
                                        'Goal "$title" added to your Vault!',
                                      );
                                      _runVaultSequence();
                                    }
                                  } on ApiException catch (e) {
                                    setSheetState(() => saving = false);
                                    if (mounted) {
                                      AppSnackbar.error(context, e.message);
                                    }
                                  } catch (_) {
                                    setSheetState(() => saving = false);
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryAccent,
                            foregroundColor: AppColors.background,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            'Create Goal',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _recordVaultBoost({
    required SavingsGoalItem goal,
    required String entryType,
    required double amount,
    String? note,
  }) async {
    try {
      final unlocked = await VaultRepository.instance.recordEntry(
        goalId: goal.id,
        entryType: entryType,
        amount: amount,
        note: note,
      );
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      final s = AppSettings.instance;
      if (unlocked != null) {
        AppSnackbar.success(
          context,
          unlocked == 100
              ? 'GOAL UNLOCKED! ${goal.title} hit 100%!'
              : 'Milestone unlocked: $unlocked% of ${goal.title} reached!',
        );
      } else {
        AppSnackbar.success(
          context,
          'Added ${s.money(amount)} to ${goal.title}!',
        );
      }
      _runVaultSequence();
    } on ApiException catch (e) {
      if (mounted) AppSnackbar.error(context, e.message);
    }
  }

  Future<void> _openGoalActionSheet(SavingsGoalItem goal) async {
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    bool isWithdraw = false;
    bool saving = false;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final s = AppSettings.instance;
          final accent =
              isWithdraw ? AppColors.danger : AppColors.primaryAccent;

          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
              decoration: const BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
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
                    const SizedBox(height: 16),
                    Text(
                      goal.title,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Saved ${s.money(goal.savedAmount)} of ${s.money(goal.targetAmount)} (${goal.progressPct}%)',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Quick Beat-a-Craving Boost Chips
                    const Text(
                      '1-TAP DOPAMINE BOOSTS',
                      style: TextStyle(
                        color: AppColors.secondaryAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final boost in const [
                          ('Chai at Home +₹30', 30.0),
                          ('Metro vs Cab +₹120', 120.0),
                          ('Skipped Delivery +₹250', 250.0),
                          ('Weekend Discipline +₹500', 500.0),
                        ])
                          ActionChip(
                            label: Text(boost.$1),
                            backgroundColor: AppColors.inputSurface,
                            side: BorderSide(
                              color: AppColors.primaryAccent
                                  .withValues(alpha: 0.4),
                            ),
                            labelStyle: const TextStyle(
                              color: AppColors.primaryAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _recordVaultBoost(
                                goal: goal,
                                entryType: 'craving_boost',
                                amount: boost.$2,
                                note: boost.$1,
                              );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Deposit')),
                            selected: !isWithdraw,
                            showCheckmark: false,
                            onSelected: (_) =>
                                setSheetState(() => isWithdraw = false),
                            selectedColor: AppColors.primaryAccent,
                            backgroundColor: AppColors.inputSurface,
                            labelStyle: TextStyle(
                              color: !isWithdraw
                                  ? AppColors.background
                                  : AppColors.textMuted,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: Center(
                              child: Text(
                                goal.pinLocked ? 'Withdraw (PIN)' : 'Withdraw',
                              ),
                            ),
                            selected: isWithdraw,
                            showCheckmark: false,
                            onSelected: (_) =>
                                setSheetState(() => isWithdraw = true),
                            selectedColor: AppColors.danger,
                            backgroundColor: AppColors.inputSurface,
                            labelStyle: TextStyle(
                              color: isWithdraw
                                  ? AppColors.background
                                  : AppColors.textMuted,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: TextStyle(
                        color: accent,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        prefixText: '${s.currency} ',
                        prefixStyle: TextStyle(
                          color: accent,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                        hintText: 'Amount',
                        hintStyle:
                            const TextStyle(color: AppColors.textMuted),
                        filled: true,
                        fillColor: AppColors.inputSurface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      style: const TextStyle(color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Note (optional)',
                        hintStyle:
                            const TextStyle(color: AppColors.textMuted),
                        filled: true,
                        fillColor: AppColors.inputSurface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        onPressed: saving
                            ? null
                            : () async {
                                final amt = double.tryParse(
                                  amountCtrl.text.trim().replaceAll(',', ''),
                                );
                                if (amt == null || amt <= 0) {
                                  AppSnackbar.warning(
                                    context,
                                    'Enter a valid amount.',
                                  );
                                  return;
                                }
                                if (isWithdraw && goal.pinLocked) {
                                  final ok = await showPinVerifySheet(
                                    context,
                                    title: 'Goal is PIN-Locked',
                                    subtitle:
                                        'Verify your PIN to withdraw from "${goal.title}".',
                                  );
                                  if (!ok || !ctx.mounted) return;
                                }
                                setSheetState(() => saving = true);
                                try {
                                  await VaultRepository.instance.recordEntry(
                                    goalId: goal.id,
                                    entryType:
                                        isWithdraw ? 'withdraw' : 'deposit',
                                    amount: amt,
                                    note: noteCtrl.text.trim(),
                                  );
                                  if (!ctx.mounted) return;
                                  Navigator.pop(ctx);
                                  if (mounted) {
                                    HapticFeedback.mediumImpact();
                                    AppSnackbar.success(
                                      context,
                                      isWithdraw
                                          ? 'Withdrew ${s.money(amt)} from ${goal.title}.'
                                          : 'Deposited ${s.money(amt)} into ${goal.title}!',
                                    );
                                    _runVaultSequence();
                                  }
                                } on ApiException catch (e) {
                                  setSheetState(() => saving = false);
                                  if (mounted) {
                                    AppSnackbar.error(context, e.message);
                                  }
                                } catch (_) {
                                  setSheetState(() => saving = false);
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: AppColors.background,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Text(
                          isWithdraw ? 'Confirm Withdrawal' : 'Add to Goal',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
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

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: AppColors.primaryAccent),
        title: const Text(
          'Savings Vault',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'New Savings Goal',
            onPressed: _openCreateGoalSheet,
            icon: const Icon(
              Icons.add_circle_outline_rounded,
              color: AppColors.primaryAccent,
            ),
          ),
          IconButton(
            tooltip: 'Reprint Ledger',
            onPressed: _runVaultSequence,
            icon: const Icon(
              Icons.receipt_long_rounded,
              color: AppColors.primaryAccent,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([
            settings,
            VaultRepository.instance,
            ExpenseRepository.instance,
          ]),
          builder: (context, _) {
            final user = AuthRepository.instance.currentUser.value;
            final memberSince = user?.createdAt ?? DateTime.now();
            final data = VaultRepository.instance.data;

            final todaySpent = ExpenseRepository.instance.totalOn(DateTime.now());
            final fallbackSurplus =
                math.max(0.0, widget.dailyLimit - todaySpent);

            final totalSaved = data?.totalVaultSaved ?? 0.0;
            final savedMonth = data?.savedThisMonth ?? 0.0;
            final availableSurplus =
                data?.todayAvailableSurplus ?? fallbackSurplus;
            final goals = data?.goals ?? const <SavingsGoalItem>[];
            final entries = data?.recentEntries ?? const <VaultLedgerEntry>[];

            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: RefreshIndicator(
                  color: AppColors.primaryAccent,
                  backgroundColor: AppColors.inputSurface,
                  onRefresh: () => VaultRepository.instance.load(),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                    children: [
                      _build3dVaultCard(
                        settings: settings,
                        totalSaved: totalSaved,
                        savedThisMonth: savedMonth,
                        availableSurplus: availableSurplus,
                        memberSince: memberSince,
                        holderName: user?.displayName,
                      ),
                      const SizedBox(height: 12),
                      if (availableSurplus > 0)
                        _buildSurplusLockBanner(
                          settings: settings,
                          surplus: availableSurplus,
                          primaryGoal: goals.isNotEmpty ? goals.first : null,
                        ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Your Goal Buckets',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _openCreateGoalSheet,
                            icon: const Icon(
                              Icons.add_rounded,
                              size: 18,
                              color: AppColors.primaryAccent,
                            ),
                            label: const Text(
                              'New Goal',
                              style: TextStyle(
                                color: AppColors.primaryAccent,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (goals.isEmpty)
                        _buildEmptyGoalsCard()
                      else
                        for (final g in goals) _buildGoalCard(settings, g),
                      const SizedBox(height: 20),
                      _buildReceiptPrinter(settings, totalSaved, entries),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSurplusLockBanner({
    required AppSettings settings,
    required double surplus,
    SavingsGoalItem? primaryGoal,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primaryAccent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.primaryAccent.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primaryAccent.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.bolt_rounded,
              color: AppColors.primaryAccent,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Beating today's budget by ${settings.money(surplus)}",
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  primaryGoal != null
                      ? 'Lock it into "${primaryGoal.title}" before spending it!'
                      : "Create a goal to lock in today's unspent surplus!",
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () {
              if (primaryGoal == null) {
                _openCreateGoalSheet();
              } else {
                _recordVaultBoost(
                  goal: primaryGoal,
                  entryType: 'surplus_lock',
                  amount: surplus,
                  note: 'Locked unspent daily allowance',
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryAccent,
              foregroundColor: AppColors.background,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            child: Text(
              primaryGoal == null ? 'Set Goal' : 'Lock',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyGoalsCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.inputSurface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          const Text(
            'Create goals like Dream Home, New Car, or Emergency Shield — then lock in daily surplus and craving boosts.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _openCreateGoalSheet,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Create First Goal'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryAccent,
              foregroundColor: AppColors.background,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGoalCard(AppSettings s, SavingsGoalItem goal) {
    final accent = ExpenseCategories.colorFromHex(goal.colorHex);
    final ratio =
        goal.targetAmount > 0 ? (goal.savedAmount / goal.targetAmount).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openGoalActionSheet(goal),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.inputSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: accent.withValues(alpha: 0.32),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _iconForGoal(goal.iconKey),
                      color: accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                goal.title,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (goal.pinLocked) ...[
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.lock_outline_rounded,
                                size: 14,
                                color: AppColors.warning,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${s.money(goal.savedAmount)} of ${s.money(goal.targetAmount)}',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${goal.progressPct}%',
                      style: TextStyle(
                        color: accent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 7,
                  backgroundColor: AppColors.background,
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    goal.requiredDailyPace != null && goal.requiredDailyPace! > 0
                        ? 'Pace: ${s.money(goal.requiredDailyPace!)}/day'
                        : 'Tap to boost or deposit',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
                  if (goal.milestoneReached > 0)
                    Text(
                      goal.milestoneReached == 100
                          ? 'Completed!'
                          : '${goal.milestoneReached}% Milestone',
                      style: TextStyle(
                        color: accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _build3dVaultCard({
    required AppSettings settings,
    required double totalSaved,
    required double savedThisMonth,
    required double availableSurplus,
    required DateTime memberSince,
    String? holderName,
  }) {
    const accent = AppColors.primaryAccent;

    return GestureDetector(
      onTap: _toggleVaultDoor,
      onHorizontalDragUpdate: (details) {
        setState(() {
          _dragAngleY =
              (_dragAngleY + details.delta.dx * 0.008).clamp(-0.45, 0.45);
        });
      },
      onHorizontalDragEnd: (_) => setState(() => _dragAngleY = 0.0),
      child: AnimatedBuilder(
        animation: _cardController,
        builder: (context, child) {
          final introT = Curves.easeOutBack.transform(_cardController.value);
          final introAngle = (1 - introT) * 0.35;
          final angleY = introAngle + _dragAngleY;

          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angleY)
              ..rotateX(-0.04),
            child: child,
          );
        },
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF232834),
                AppColors.inputSurface,
                Color(0xFF12151C),
              ],
            ),
            border: Border.all(
              color: accent.withValues(alpha: 0.4),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 24,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          _vaultOpen
                              ? Icons.lock_open_rounded
                              : Icons.lock_rounded,
                          color: accent,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'GOAL VAULT',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.8,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.background.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Since ${memberSince.day} ${_months[memberSince.month - 1]} ${memberSince.year}',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              const Text(
                'Total Locked Across Goals',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  settings.money(totalSaved),
                  style: const TextStyle(
                    color: accent,
                    fontSize: 38,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.background.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Saved This Month',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '+${settings.money(savedThisMonth)}',
                            style: const TextStyle(
                              color: AppColors.primaryAccent,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 32,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Ready to Lock Today',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            settings.money(availableSurplus),
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (holderName != null &&
                  holderName != 'Complete your profile') ...[
                const SizedBox(height: 14),
                Text(
                  holderName.toUpperCase(),
                  style: TextStyle(
                    color: AppColors.textMuted.withValues(alpha: 0.75),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2.0,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReceiptPrinter(
    AppSettings settings,
    double totalSaved,
    List<VaultLedgerEntry> entries,
  ) {
    return Column(
      children: [
        Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: AppColors.inputSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Center(
            child: Container(
              height: 5,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: AnimatedBuilder(
            animation: _receiptController,
            builder: (context, child) {
              final factor = Curves.easeOutCubic.transform(
                _receiptController.value,
              );
              return ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: factor,
                  child: child,
                ),
              );
            },
            child: Stack(
              children: [
                CustomPaint(
                  painter: _SerratedReceiptPainter(
                    fillColor: const Color(0xFF1F2430),
                    borderColor: Colors.white.withValues(alpha: 0.08),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(
                          child: Text(
                            'VAULT LEDGER',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 3.0,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Center(
                          child: Text(
                            'GOAL DEPOSITS & SURPLUS LOCKS',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _dashedDivider(),
                        const SizedBox(height: 14),
                        if (entries.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              "No vault entries yet. Lock today's surplus or boost a goal!",
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          )
                        else
                          for (final e in entries.take(8))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          e.goalTitle,
                                          style: const TextStyle(
                                            color: AppColors.textPrimary,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (e.note != null &&
                                            e.note!.isNotEmpty)
                                          Text(
                                            e.note!,
                                            style: const TextStyle(
                                              color: AppColors.textMuted,
                                              fontSize: 11,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${e.isWithdrawal ? '-' : '+'}${settings.money(e.amount)}',
                                    style: TextStyle(
                                      color: e.isWithdrawal
                                          ? AppColors.danger
                                          : AppColors.primaryAccent,
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        const SizedBox(height: 8),
                        _dashedDivider(),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'ALL-TIME VAULT',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              settings.money(totalSaved),
                              style: const TextStyle(
                                color: AppColors.primaryAccent,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        SizedBox(
                          height: 34,
                          child: CustomPaint(painter: _BarcodePainter()),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 22,
                  bottom: 64,
                  child: AnimatedBuilder(
                    animation: _stampController,
                    builder: (context, child) {
                      if (_stampController.value == 0) {
                        return const SizedBox.shrink();
                      }
                      final t = Curves.elasticOut.transform(
                        _stampController.value,
                      );
                      final scale = 1.9 - (0.9 * t);
                      return Opacity(
                        opacity: _stampController.value.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: scale,
                          child: Transform.rotate(
                            angle: -0.22,
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.primaryAccent.withValues(alpha: 0.65),
                          width: 2.5,
                        ),
                      ),
                      padding: const EdgeInsets.all(4),
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color:
                                AppColors.primaryAccent.withValues(alpha: 0.45),
                            width: 1,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'VAULTED',
                          style: TextStyle(
                            color: AppColors.primaryAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _dashedDivider() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = (constraints.maxWidth / 8).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(
            count,
            (_) => Container(
              width: 4,
              height: 1,
              color: Colors.white.withValues(alpha: 0.14),
            ),
          ),
        );
      },
    );
  }
}

class _SerratedReceiptPainter extends CustomPainter {
  _SerratedReceiptPainter({
    required this.fillColor,
    required this.borderColor,
  });

  final Color fillColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    const toothWidth = 10.0;
    const toothHeight = 6.0;

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - toothHeight);

    double x = size.width;
    while (x > 0) {
      final nextX = math.max(0.0, x - toothWidth / 2);
      path.lineTo(nextX, size.height);
      final upX = math.max(0.0, x - toothWidth);
      path.lineTo(upX, size.height - toothHeight);
      x -= toothWidth;
    }

    path.close();

    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BarcodePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const pattern = [
      2, 1, 3, 1, 2, 2, 1, 3, 1, 1, 2, 3, 2, 1, 2, 1, 3, 2, 1, 2, 1, 3, 1, 2,
    ];
    final totalUnits = pattern.fold<int>(0, (s, v) => s + v + 1);
    final unitWidth = size.width / totalUnits;
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.45);

    double x = 0;
    for (final bar in pattern) {
      final w = bar * unitWidth;
      canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), paint);
      x += w + unitWidth;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
