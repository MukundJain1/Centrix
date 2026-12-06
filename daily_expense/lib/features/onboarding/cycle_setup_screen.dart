import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../../core/utils/currency_format.dart';
import '../../core/widgets/ios_kit.dart';
import '../auth/data/auth_repository.dart';
import '../dashboard/dashboard_screen.dart';
import 'budget_storage.dart';
import 'data/baseline_repository.dart';

class CycleSetupScreen extends StatefulWidget {
  final double monthlySurplus;
  final String currency;

  const CycleSetupScreen({
    super.key,
    required this.monthlySurplus,
    required this.currency,
  });

  @override
  State<CycleSetupScreen> createState() => _CycleSetupScreenState();
}

class _CycleSetupScreenState extends State<CycleSetupScreen> {
  int _paydayDate = 1;
  final TextEditingController _balanceController = TextEditingController();
  bool _saving = false;

  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _offset = ValueNotifier<double>(0);

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.hasClients) _offset.value = _scroll.offset;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  // =========================================================================
  //  LOGIC (unchanged behaviour)
  // =========================================================================

  int get _daysUntilPayday {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final DateTime nextPayday;

    if (today.day < _paydayDate) {
      final daysInCurrentMonth = DateTime(today.year, today.month + 1, 0).day;
      final actualPayday =
          _paydayDate > daysInCurrentMonth ? daysInCurrentMonth : _paydayDate;
      nextPayday = DateTime(today.year, today.month, actualPayday);
    } else {
      final daysInNextMonth = DateTime(today.year, today.month + 2, 0).day;
      final actualPayday =
          _paydayDate > daysInNextMonth ? daysInNextMonth : _paydayDate;
      nextPayday = DateTime(today.year, today.month + 1, actualPayday);
    }

    int days = nextPayday.difference(today).inDays;
    if (days == 0) {
      days = DateTime(today.year, today.month + 1, 0).day;
    }
    return days;
  }

  Future<void> _finishSetup() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();

    final currentBalance = double.tryParse(_balanceController.text.trim()) ?? 0;
    if (currentBalance <= 0) {
      HapticFeedback.heavyImpact();
      AppSnackbar.error(context, 'Please enter your current balance.');
      return;
    }

    setState(() => _saving = true);

    try {
      final me = await BaselineRepository.instance.saveCycle(
        payday: _paydayDate,
        currentBalance: currentBalance,
      );
      AuthRepository.instance.currentUser.value = me;

      final dailyLimit =
          me.dailyLimit ?? (currentBalance / _daysUntilPayday);

      await BudgetStorage.save(
        dailyLimit: dailyLimit,
        currency: widget.currency,
        payday: _paydayDate,
        monthlySurplus: widget.monthlySurplus,
      );

      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => DashboardScreen(dailyBudgetLimit: dailyLimit),
        ),
        (route) => false,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(
        context,
        'Could not save your salary cycle. Please try again.',
      );
    }
  }

  // =========================================================================
  //  UI helpers
  // =========================================================================

  String _ordinal(int day) {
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

  String _nextPaydayLabel(int daysLeft) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = today.add(Duration(days: daysLeft));
    return '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';
  }

  Widget _badge(IconData icon, Color color) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.30), color.withValues(alpha: 0.12)],
        ),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }

  Widget _buildIntro() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.primaryAccent.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 2; i++) ...[
                    Container(
                      width: i == 1 ? 16 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: AppColors.primaryAccent
                            .withValues(alpha: i == 1 ? 1 : 0.4),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  const SizedBox(width: 4),
                  const Text(
                    'STEP 2 OF 2',
                    style: TextStyle(
                      color: AppColors.primaryAccent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Text(
            'When do you get paid?',
            style: AppText.displayFont(fontSize: 34, letterSpacing: -1.1),
          ),
          const SizedBox(height: 8),
          const Text(
            'We use this to reset your cycle automatically.',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textMuted,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaydayCard() {
    return FloatingCard(
      tint: AppColors.primaryAccent,
      phase: 0.0,
      scrollController: _scroll,
      margin: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _badge(Icons.event_repeat_rounded, AppColors.primaryAccent),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Salary date',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (c, a) => ScaleTransition(
                  scale: a,
                  child: FadeTransition(opacity: a, child: c),
                ),
                child: Container(
                  key: ValueKey(_paydayDate),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.primaryAccent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _ordinal(_paydayDate),
                    style: AppText.displayFont(
                      fontSize: 15,
                      letterSpacing: -0.2,
                      color: AppColors.primaryAccent,
                      tabular: true,
                    ),
                  ),
                ),
              ),
            ],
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
              final selected = day == _paydayDate;
              return Pressable(
                scale: 0.86,
                onTap: () {
                  if (day == _paydayDate) return;
                  HapticFeedback.selectionClick();
                  setState(() => _paydayDate = day);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    gradient: selected
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: AppColors.mintCardGradient,
                          )
                        : null,
                    color: selected ? null : Colors.black.withValues(alpha: 0.28),
                    border: Border.all(
                      color: selected
                          ? AppColors.primaryAccent
                          : AppColors.hairline,
                    ),
                    boxShadow: [
                      if (selected)
                        BoxShadow(
                          color: AppColors.primaryAccent.withValues(alpha: 0.4),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                    ],
                  ),
                  child: Text(
                    '$day',
                    style: AppText.displayFont(
                      fontSize: 14.5,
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
          const SizedBox(height: 14),
          const Text(
            'Short months use their last day automatically.',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCountdownCard(int daysLeft) {
    final ratio = (daysLeft / 31).clamp(0.0, 1.0).toDouble();

    return FloatingCard(
      tint: AppColors.secondaryAccent,
      phase: 0.35,
      scrollController: _scroll,
      margin: const EdgeInsets.only(bottom: 30),
      child: Row(
        children: [
          SizedBox(
            width: 82,
            height: 82,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: ratio),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 82,
                    height: 82,
                    child: CircularProgressIndicator(
                      value: v,
                      strokeWidth: 7,
                      strokeCap: StrokeCap.round,
                      backgroundColor: Colors.black.withValues(alpha: 0.35),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.secondaryAccent,
                      ),
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      '$daysLeft',
                      key: ValueKey(daysLeft),
                      style: AppText.displayFont(
                        fontSize: 28,
                        letterSpacing: -1,
                        tabular: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  daysLeft == 1 ? 'day until payday' : 'days until payday',
                  style: AppText.displayFont(
                    fontSize: 17,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_rounded,
                      size: 13,
                      color: AppColors.secondaryAccent,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: Text(
                          'Next payday · ${_nextPaydayLabel(daysLeft)}',
                          key: ValueKey(daysLeft),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12.5,
                          ),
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
    );
  }

  Widget _buildBalanceCard(int daysLeft) {
    final balance = double.tryParse(_balanceController.text.trim()) ?? 0;
    final estimate = balance > 0 ? balance / daysLeft : 0.0;

    return FloatingCard(
      tint: AppColors.tertiaryAccent,
      phase: 0.7,
      scrollController: _scroll,
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _badge(
                Icons.account_balance_wallet_rounded,
                AppColors.tertiaryAccent,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Money left to spend',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.30),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.hairline),
            ),
            child: TextField(
              controller: _balanceController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
              ],
              onChanged: (_) => setState(() {}),
              cursorColor: AppColors.tertiaryAccent,
              style: AppText.displayFont(
                fontSize: 36,
                letterSpacing: -1.2,
                tabular: true,
              ),
              decoration: InputDecoration(
                border: InputBorder.none,
                prefixText: "${widget.currency} ",
                prefixStyle: AppText.displayFont(
                  fontSize: 36,
                  letterSpacing: -1.2,
                  color: AppColors.tertiaryAccent,
                  tabular: true,
                ),
                hintText: "0",
                hintStyle: AppText.displayFont(
                  fontSize: 36,
                  letterSpacing: -1.2,
                  color: AppColors.textMuted.withValues(alpha: 0.5),
                  tabular: true,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 15,
                color: AppColors.tertiaryAccent,
              ),
              const SizedBox(width: 6),
              const Text(
                'Estimated daily budget',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              _MoneyText(
                value: estimate,
                currency: widget.currency,
                style: AppText.displayFont(
                  fontSize: 19,
                  letterSpacing: -0.5,
                  color: AppColors.tertiaryAccent,
                  tabular: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final topPad = MediaQuery.paddingOf(context).top + GlassTopBar.height;
    final daysLeft = _daysUntilPayday;
    final canPop = Navigator.canPop(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          const Positioned.fill(
            child: AmbientGlow(
              primary: AppColors.primaryAccent,
              secondary: AppColors.secondaryAccent,
            ),
          ),
          Positioned.fill(
            child: Column(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 580),
                      child: ListView(
                        controller: _scroll,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(hPad, topPad, hPad, 24),
                        children: [
                          Reveal(index: 0, child: _buildIntro()),
                          const SizedBox(height: 26),
                          Reveal(index: 1, child: _buildPaydayCard()),
                          Reveal(
                            index: 2,
                            child: _buildCountdownCard(daysLeft),
                          ),
                          Reveal(
                            index: 3,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(4, 0, 4, 18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Current balance',
                                    style: AppText.displayFont(
                                      fontSize: 28,
                                      letterSpacing: -0.9,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    "You have $daysLeft days until your next payday. How much money do you have left in your accounts to spend until then?",
                                    style: const TextStyle(
                                      fontSize: 14,
                                      color: AppColors.textMuted,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Reveal(index: 4, child: _buildBalanceCard(daysLeft)),
                        ],
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 16),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
                    child: Center(
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 580),
                        child: PrimaryActionButton(
                          label: 'Start Budgeting',
                          icon: Icons.arrow_forward_rounded,
                          loading: _saving,
                          onTap: _finishSetup,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          GlassTopBar(
            title: 'Salary cycle',
            offset: _offset,
            onBack: canPop ? () => Navigator.of(context).maybePop() : null,
          ),
        ],
      ),
    );
  }
}

class _MoneyText extends StatelessWidget {
  const _MoneyText({
    required this.value,
    required this.currency,
    required this.style,
  });

  final double value;
  final String currency;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text(
        CurrencyFormat.format(v, currency),
        maxLines: 1,
        style: style,
      ),
    );
  }
}