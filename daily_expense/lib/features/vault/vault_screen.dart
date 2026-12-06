import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../../core/widgets/ios_kit.dart';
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
  final ScrollController _scroll = ScrollController();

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
      duration: const Duration(milliseconds: 850),
    );
    _receiptController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _stampController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    VaultRepository.instance.load();
    _runVaultSequence();
  }

  Future<void> _runVaultSequence() async {
    _dragAngleY = 0.0;
    _cardController.forward(from: 0);
    await Future.delayed(const Duration(milliseconds: 240));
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
    _scroll.dispose();
    _cardController.dispose();
    _receiptController.dispose();
    _stampController.dispose();
    super.dispose();
  }

  IconData _iconForGoal(String key) =>
      _goalIcons[key] ?? Icons.savings_outlined;

  Color _pastelTintForIndex(int index) {
    switch (index % 3) {
      case 0:
        return AppColors.primaryAccent;
      case 1:
        return AppColors.secondaryAccent;
      default:
        return AppColors.tertiaryAccent;
    }
  }

  // =========================================================================
  //  SHEETS (logic unchanged)
  // =========================================================================

  Future<void> _openCreateGoalSheet() async {
    final titleCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    String goalType = 'emergency';
    String iconKey = 'emergency';
    String colorHex = '#BCE8E4';
    DateTime? targetDate;
    bool pinLocked = false;
    bool saving = false;

    const templates = [
      ('emergency', 'Emergency Shield', 'emergency', '#BCE8E4'),
      ('car', 'New Bike / Car', 'car', '#E7F58D'),
      ('vacation', 'Vacation Fund', 'vacation', '#CBBEE9'),
      ('gadget', 'Tech & Gadgets', 'gadget', '#BCE8E4'),
      ('house', 'Home Fund', 'house', '#E7F58D'),
      ('custom', 'Custom Goal', 'savings', '#CBBEE9'),
    ];

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final s = AppSettings.instance;

          return SheetSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'New Savings Goal',
                  style: AppText.displayFont(fontSize: 24, letterSpacing: -0.7),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Sweep daily unspent surplus into a dedicated target.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in templates)
                      SoftChip(
                        label: t.$2,
                        icon: _iconForGoal(t.$3),
                        color: ExpenseCategories.colorFromHex(t.$4),
                        selected: goalType == t.$1,
                        onTap: () {
                          HapticFeedback.selectionClick();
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
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: titleCtrl,
                  textCapitalization: TextCapitalization.words,
                  cursorColor: AppColors.secondaryAccent,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                  ),
                  decoration: iosInputDecoration(
                    hint: 'Goal name (e.g. Emergency Buffer)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: targetCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  cursorColor: AppColors.secondaryAccent,
                  style: AppText.displayFont(
                    fontSize: 24,
                    color: AppColors.secondaryAccent,
                    letterSpacing: -0.6,
                    tabular: true,
                  ),
                  decoration: iosInputDecoration(
                    hint: 'Target amount (e.g. 50000)',
                    prefixText: '${s.currency} ',
                    prefixStyle: AppText.displayFont(
                      fontSize: 22,
                      color: AppColors.secondaryAccent,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Pressable(
                  scale: 0.98,
                  onTap: () async {
                    final now = DateTime.now();
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: now.add(const Duration(days: 180)),
                      firstDate: now.add(const Duration(days: 1)),
                      lastDate: DateTime(now.year + 15),
                      builder: (dCtx, child) => Theme(
                        data: Theme.of(dCtx).copyWith(
                          colorScheme: const ColorScheme.dark(
                            primary: AppColors.secondaryAccent,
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
                      horizontal: 16,
                      vertical: 15,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.30),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.event_available_rounded,
                          size: 20,
                          color: AppColors.primaryAccent,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            targetDate == null
                                ? 'Target date (optional)'
                                : 'Target: ${targetDate!.day}/${targetDate!.month}/${targetDate!.year}',
                            style: TextStyle(
                              color: targetDate == null
                                  ? AppColors.textMuted
                                  : AppColors.textPrimary,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: AppColors.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PIN-Lock withdrawals',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Require account PIN before withdrawing.',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      CupertinoSwitch(
                        value: pinLocked,
                        activeTrackColor: AppColors.primaryAccent,
                        onChanged: (v) {
                          HapticFeedback.selectionClick();
                          setSheetState(() => pinLocked = v);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                PrimaryActionButton(
                  label: 'Create Goal',
                  loading: saving,
                  color: AppColors.secondaryAccent,
                  onTap: () async {
                    final title = titleCtrl.text.trim();
                    final target = double.tryParse(
                      targetCtrl.text.trim().replaceAll(',', ''),
                    );
                    if (title.isEmpty || target == null || target <= 0) {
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
                          'Goal "$title" added to Vault!',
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
                ),
              ],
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
              ? 'GOAL UNLOCKED! ${goal.title} reached 100%!'
              : 'Milestone unlocked: $unlocked% of ${goal.title}!',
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
          final s = AppSettings.instance;
          final accent =
              isWithdraw ? AppColors.danger : AppColors.secondaryAccent;

          return SheetSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  goal.title,
                  style: AppText.displayFont(fontSize: 24, letterSpacing: -0.7),
                ),
                const SizedBox(height: 4),
                Text(
                  'Saved ${s.money(goal.savedAmount)} of ${s.money(goal.targetAmount)} (${goal.progressPct}%)',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 18),
                const SectionLabel(
                  '1-tap savings boosts',
                  color: AppColors.primaryAccent,
                ),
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
                      SoftChip(
                        label: boost.$1,
                        icon: Icons.bolt_rounded,
                        color: AppColors.primaryAccent,
                        onTap: () {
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
                const SizedBox(height: 20),
                SlidingSegmented<bool>(
                  value: isWithdraw,
                  thumbColor: accent,
                  thumbTextColor: isWithdraw
                      ? AppColors.textPrimary
                      : AppColors.textOnPastel,
                  options: {
                    false: 'Deposit',
                    true: goal.pinLocked ? 'Withdraw (PIN)' : 'Withdraw',
                  },
                  onChanged: (v) {
                    HapticFeedback.selectionClick();
                    setSheetState(() => isWithdraw = v);
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  cursorColor: accent,
                  style: AppText.displayFont(
                    fontSize: 26,
                    color: accent,
                    letterSpacing: -0.8,
                    tabular: true,
                  ),
                  decoration: iosInputDecoration(
                    hint: 'Amount',
                    accent: accent,
                    prefixText: '${s.currency} ',
                    prefixStyle: AppText.displayFont(
                      fontSize: 24,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  cursorColor: accent,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15.5,
                  ),
                  decoration: iosInputDecoration(
                    hint: 'Note (optional)',
                    accent: accent,
                  ),
                ),
                const SizedBox(height: 20),
                PrimaryActionButton(
                  label: isWithdraw ? 'Confirm Withdrawal' : 'Add to Goal',
                  loading: saving,
                  color: accent,
                  onTap: () async {
                    final amt = double.tryParse(
                      amountCtrl.text.trim().replaceAll(',', ''),
                    );
                    if (amt == null || amt <= 0) {
                      AppSnackbar.warning(context, 'Enter a valid amount.');
                      return;
                    }
                    if (isWithdraw && goal.pinLocked) {
                      final ok = await showPinVerifySheet(
                        context,
                        title: 'Goal is PIN-Locked',
                        subtitle:
                            'Verify PIN to withdraw from "${goal.title}".',
                      );
                      if (!ok || !ctx.mounted) return;
                    }
                    setSheetState(() => saving = true);
                    try {
                      await VaultRepository.instance.recordEntry(
                        goalId: goal.id,
                        entryType: isWithdraw ? 'withdraw' : 'deposit',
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
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // =========================================================================
  //  PAGE
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;

    return ListenableBuilder(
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
        final fallbackSurplus = math.max(0.0, widget.dailyLimit - todaySpent);

        final totalSaved = data?.totalVaultSaved ?? 0.0;
        final savedMonth = data?.savedThisMonth ?? 0.0;
        final availableSurplus = data?.todayAvailableSurplus ?? fallbackSurplus;
        final goals = data?.goals ?? const <SavingsGoalItem>[];
        final entries = data?.recentEntries ?? const <VaultLedgerEntry>[];

        return IosPage(
          title: 'Savings Vault',
          controller: _scroll,
          maxWidth: 600,
          bottomPadding: 40,
          onBack: () => Navigator.of(context).maybePop(),
          onRefresh: () => VaultRepository.instance.load(),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RoundIconButton(
                filled: false,
                size: 38,
                icon: Icons.receipt_long_rounded,
                color: AppColors.primaryAccent,
                onTap: () {
                  HapticFeedback.selectionClick();
                  _runVaultSequence();
                },
              ),
              const SizedBox(width: 8),
              RoundIconButton(
                filled: false,
                size: 38,
                icon: Icons.add_rounded,
                color: AppColors.secondaryAccent,
                onTap: _openCreateGoalSheet,
              ),
            ],
          ),
          children: [
            _build3dPastelVaultCard(
              settings: settings,
              totalSaved: totalSaved,
              savedThisMonth: savedMonth,
              availableSurplus: availableSurplus,
              memberSince: memberSince,
              holderName: user?.displayName,
            ),
            if (availableSurplus > 0)
              _buildSurplusSweepBanner(
                settings: settings,
                surplus: availableSurplus,
                primaryGoal: goals.isNotEmpty ? goals.first : null,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 0, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Goal Buckets',
                    style: AppText.displayFont(fontSize: 22, letterSpacing: -0.7),
                  ),
                  Pressable(
                    scale: 0.93,
                    onTap: _openCreateGoalSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 16,
                            color: AppColors.secondaryAccent,
                          ),
                          SizedBox(width: 3),
                          Text(
                            'New Goal',
                            style: TextStyle(
                              color: AppColors.secondaryAccent,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (goals.isEmpty)
              _buildEmptyGoalsCard()
            else
              for (int i = 0; i < goals.length; i++)
                _buildGoalCard(
                  settings,
                  goals[i],
                  _pastelTintForIndex(i),
                  i,
                ),
            const SizedBox(height: 10),
            _buildReceiptPrinter(settings, totalSaved, entries),
          ],
        );
      },
    );
  }

  Widget _build3dPastelVaultCard({
    required AppSettings settings,
    required double totalSaved,
    required double savedThisMonth,
    required double availableSurplus,
    required DateTime memberSince,
    String? holderName,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: GestureDetector(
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
                ..rotateX(-0.03),
              child: child,
            );
          },
          child: PastelCard(
            colors: AppColors.mintCardGradient,
            radius: 30,
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:
                                AppColors.textOnPastel.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            _vaultOpen
                                ? Icons.lock_open_rounded
                                : Icons.lock_rounded,
                            color: AppColors.textOnPastel,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'GOAL VAULT',
                          style: TextStyle(
                            color: AppColors.textOnPastel,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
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
                        color: AppColors.textOnPastel.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Since ${_months[memberSince.month - 1]} ${memberSince.year}',
                        style: const TextStyle(
                          color: AppColors.textOnPastel,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  'Total Locked Across Goals',
                  style: TextStyle(
                    color: AppColors.textOnPastel.withValues(alpha: 0.72),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: totalSaved),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      settings.money(v),
                      style: AppText.displayFont(
                        fontSize: 40,
                        color: AppColors.textOnPastel,
                        letterSpacing: -1.2,
                        tabular: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.textOnPastel.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _vaultStat(
                          'Saved This Month',
                          '+${settings.money(savedThisMonth)}',
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 30,
                        color: AppColors.textOnPastel.withValues(alpha: 0.14),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: _vaultStat(
                          'Leftover Today',
                          settings.money(availableSurplus),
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
                      color: AppColors.textOnPastel.withValues(alpha: 0.65),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.8,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _vaultStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppColors.textOnPastel.withValues(alpha: 0.68),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: AppText.displayFont(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textOnPastel,
              letterSpacing: -0.4,
              tabular: true,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSurplusSweepBanner({
    required AppSettings settings,
    required double surplus,
    SavingsGoalItem? primaryGoal,
  }) {
    return PastelCard(
      colors: AppColors.voltCardGradient,
      radius: 24,
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 28),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.textOnPastel.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.bolt_rounded,
              color: AppColors.textOnPastel,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sweep ${settings.money(surplus)} Leftover',
                  style: const TextStyle(
                    color: AppColors.textOnPastel,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  primaryGoal != null
                      ? 'Lock into "${primaryGoal.title}"'
                      : 'Create a goal to lock today’s savings',
                  style: TextStyle(
                    color: AppColors.textOnPastel.withValues(alpha: 0.75),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Pressable(
            scale: 0.93,
            onTap: () {
              HapticFeedback.mediumImpact();
              if (primaryGoal == null) {
                _openCreateGoalSheet();
              } else {
                _recordVaultBoost(
                  goal: primaryGoal,
                  entryType: 'surplus_lock',
                  amount: surplus,
                  note: 'Swept daily unspent surplus',
                );
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(
                color: AppColors.textOnPastel,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                primaryGoal == null ? 'Set Goal' : 'Sweep',
                style: const TextStyle(
                  color: AppColors.secondaryAccent,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyGoalsCard() {
    return FloatingCard(
      tint: AppColors.primaryAccent,
      scrollController: _scroll,
      padding: const EdgeInsets.all(22),
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          const Icon(
            Icons.savings_outlined,
            size: 34,
            color: AppColors.primaryAccent,
          ),
          const SizedBox(height: 12),
          const Text(
            'Create targets like Emergency Shield, New Bike, or Vacation — then sweep daily unspent money into them.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          PrimaryActionButton(
            label: 'Create First Goal',
            icon: Icons.add_rounded,
            color: AppColors.secondaryAccent,
            height: 48,
            onTap: _openCreateGoalSheet,
          ),
        ],
      ),
    );
  }

  Widget _buildGoalCard(
    AppSettings s,
    SavingsGoalItem goal,
    Color pastelBadge,
    int index,
  ) {
    final ratio = goal.targetAmount > 0
        ? (goal.savedAmount / goal.targetAmount).clamp(0.0, 1.0).toDouble()
        : 0.0;

    return Pressable(
      scale: 0.98,
      onTap: () {
        HapticFeedback.selectionClick();
        _openGoalActionSheet(goal);
      },
      child: FloatingCard(
        tint: pastelBadge,
        phase: (index * 0.27) % 1.0,
        scrollController: _scroll,
        margin: const EdgeInsets.only(bottom: 26),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.lerp(pastelBadge, Colors.white, 0.25)!,
                        pastelBadge,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: pastelBadge.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Icon(
                    _iconForGoal(goal.iconKey),
                    color: AppColors.textOnPastel,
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
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                          if (goal.pinLocked) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.lock_outline_rounded,
                              size: 14,
                              color: AppColors.secondaryAccent,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${s.money(goal.savedAmount)} of ${s.money(goal.targetAmount)}',
                        style: AppText.displayFont(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0,
                          color: AppColors.textMuted,
                          tabular: true,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: pastelBadge.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${goal.progressPct}%',
                    style: AppText.displayFont(
                      fontSize: 12.5,
                      letterSpacing: 0,
                      color: pastelBadge,
                      tabular: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                children: [
                  Container(
                    height: 9,
                    color: Colors.black.withValues(alpha: 0.35),
                  ),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: ratio),
                    duration: const Duration(milliseconds: 800),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => FractionallySizedBox(
                      widthFactor: v,
                      child: Container(
                        height: 9,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              pastelBadge.withValues(alpha: 0.6),
                              pastelBadge,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: pastelBadge.withValues(alpha: 0.5),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    goal.requiredDailyPace != null &&
                            goal.requiredDailyPace! > 0
                        ? 'Pace: ${s.money(goal.requiredDailyPace!)}/day'
                        : 'Tap to boost or deposit',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                if (goal.milestoneReached > 0)
                  Text(
                    goal.milestoneReached == 100
                        ? 'Completed!'
                        : '${goal.milestoneReached}% Milestone',
                    style: TextStyle(
                      color: pastelBadge,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  //  RECEIPT PRINTER (animation unchanged)
  // =========================================================================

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
            border: Border.all(color: AppColors.hairline),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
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
          padding: const EdgeInsets.symmetric(horizontal: 16),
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
                    fillColor: const Color(0xFF1B1E27),
                    borderColor: AppColors.hairline,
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
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 3.0,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Center(
                          child: Text(
                            'RECENT DEPOSITS & SWEEPS',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _dashedDivider(),
                        const SizedBox(height: 14),
                        if (entries.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'No vault entries yet. Sweep today’s surplus or boost a goal!',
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
                                    style: AppText.displayFont(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: e.isWithdrawal
                                          ? AppColors.danger
                                          : AppColors.secondaryAccent,
                                      tabular: true,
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
                              'TOTAL VAULTED',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              settings.money(totalSaved),
                              style: AppText.displayFont(
                                fontSize: 18,
                                color: AppColors.primaryAccent,
                                tabular: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 32,
                          child: CustomPaint(painter: _BarcodePainter()),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 22,
                  bottom: 60,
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
                      width: 74,
                      height: 74,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color:
                              AppColors.secondaryAccent.withValues(alpha: 0.65),
                          width: 2.5,
                        ),
                      ),
                      padding: const EdgeInsets.all(4),
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.secondaryAccent
                                .withValues(alpha: 0.45),
                            width: 1,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'VAULTED',
                          style: TextStyle(
                            color: AppColors.secondaryAccent,
                            fontSize: 10.5,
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
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.42);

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