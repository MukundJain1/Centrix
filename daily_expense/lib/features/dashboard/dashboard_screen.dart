import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../core/theme/colors.dart';
import '../../core/widgets/ios_kit.dart';
import '../auth/auth_screen.dart';
import '../auth/data/auth_models.dart';
import '../auth/data/auth_repository.dart';
import '../expenses/expense.dart';
import '../expenses/expense_repository.dart';
import '../expenses/upi_listener_bridge.dart';
import '../expenses/widgets/create_category_sheet.dart';
import '../expenses/widgets/quick_log_sheet.dart';
import '../expenses/widgets/recategorize_sheet.dart';
import '../limits/limits_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../passbook/passbook_screen.dart';
import '../profile/edit_profile_screen.dart';
import '../settings/app_settings.dart';
import '../settings/settings_screen.dart';
import '../statements/statement_import_screen.dart';
import '../summary/summary_screen.dart';
import '../vault/vault_screen.dart';

class DashboardScreen extends StatefulWidget {
  final double dailyBudgetLimit;

  const DashboardScreen({super.key, required this.dailyBudgetLimit});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  final _settings = AppSettings.instance;
  final _repo = ExpenseRepository.instance;
  bool _revealBalance = false;

  late double _dailyLimit = widget.dailyBudgetLimit;

  int _currentIndex = 0;
  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime.now();
  CalendarFormat _calendarFormat = CalendarFormat.week;
  bool _showCalendar = false;

  final ScrollController _scroll = ScrollController();
  late final PageController _cardPageController = PageController(
    viewportFraction: 0.84,
  );
  double _cardPage = 0.0;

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

  static const _tabTitles = ['Spendly', 'Passbook', 'Limits', 'Insights'];

  // =========================================================================
  //  LIFECYCLE & LOGIC (unchanged behaviour)
  // =========================================================================

  @override
  void initState() {
    super.initState();
    _settings.setDailyLimit(_dailyLimit);
    _initDataAndFirstUsePrompt();

    _cardPageController.addListener(() {
      if (_cardPageController.hasClients) {
        setState(() {
          _cardPage = _cardPageController.page ?? 0.0;
        });
      }
    });

    _settings.ensureLoaded().then((_) async {
      await _settings.syncFromServer();
      if (!mounted) return;
      setState(() {
        _calendarFormat = _settings.defaultCalendarView == CalendarView.month
            ? CalendarFormat.month
            : CalendarFormat.week;
      });
    });
    WidgetsBinding.instance.addObserver(this);
    UpiListenerBridge.instance.init();
  }

  Future<void> _initDataAndFirstUsePrompt() async {
    await _repo.load(force: true);
    if (AuthRepository.instance.currentUser.value == null) {
      await AuthRepository.instance.me().then((_) {}, onError: (_) {});
    }
    if (!mounted) return;

    if (_repo.all.isEmpty) {
      final userId = AuthRepository.instance.currentUser.value?.id ?? 'default';
      final key = 'stmt_onboarding_prompt_shown_$userId';
      final prefs = await SharedPreferences.getInstance();
      final alreadyShown = prefs.getBool(key) ?? false;
      if (!alreadyShown && mounted) {
        await prefs.setBool(key, true);
        if (!mounted) return;
        await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) =>
                const StatementImportScreen(isOnboardingPrompt: true),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cardPageController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      UpiListenerBridge.instance.flushPending();
    }
  }

  bool _isToday(DateTime d) => isSameDay(d, DateTime.now());
  String _dayLabel(DateTime d) => '${d.day} ${_months[d.month - 1]}';

  String _formatTime(DateTime d) {
    final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final minute = d.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  StartingDayOfWeek get _startingDay {
    switch (_settings.weekStart) {
      case WeekStart.monday:
        return StartingDayOfWeek.monday;
      case WeekStart.sunday:
        return StartingDayOfWeek.sunday;
      case WeekStart.saturday:
        return StartingDayOfWeek.saturday;
    }
  }

  void _goToToday() {
    final now = DateTime.now();
    HapticFeedback.selectionClick();
    setState(() {
      _selectedDay = now;
      _focusedDay = now;
    });
  }

  void _openVault({bool fromModal = false}) {
    if (fromModal) Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => VaultScreen(dailyLimit: _dailyLimit)),
    );
  }

  void _openStatementImport({bool fromModal = false}) {
    if (fromModal) Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const StatementImportScreen()),
    );
  }

  void _openManageCategories({bool fromModal = false}) {
    if (fromModal) Navigator.pop(context);
    showManageCategoriesSheet(context);
  }

  Future<void> _logout() async {
    await AuthRepository.instance.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => const AuthScreen()),
      (route) => false,
    );
  }

  Future<void> _openEditProfile() async {
    Navigator.pop(context);
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const EditProfileScreen()),
    );
  }

  Future<void> _openEditBaseline({bool fromModal = true}) async {
    if (fromModal) Navigator.pop(context);
    final newLimit = await Navigator.push<double>(
      context,
      MaterialPageRoute(
        builder: (_) => const OnboardingScreen(isEditing: true),
      ),
    );
    if (newLimit != null && mounted) {
      _settings.setDailyLimit(newLimit);
      setState(() => _dailyLimit = newLimit);
    }
  }

  void _openSettings() {
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }

  // =========================================================================
  //  PROFILE SHEET
  // =========================================================================

  void _openProfileModal() {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => SheetSurface(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder<MeModel?>(
              valueListenable: AuthRepository.instance.currentUser,
              builder: (context, user, _) {
                return PastelCard(
                  colors: AppColors.mintCardGradient,
                  radius: 26,
                  padding: const EdgeInsets.all(18),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 62,
                        height: 62,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.textOnPastel.withValues(alpha: 0.10),
                          border: Border.all(
                            color:
                                AppColors.textOnPastel.withValues(alpha: 0.18),
                            width: 1.5,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          user?.initials ?? 'U',
                          style: AppText.displayFont(
                            fontSize: 24,
                            color: AppColors.textOnPastel,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.displayName ?? 'Complete your profile',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.displayFont(
                                fontSize: 20,
                                color: AppColors.textOnPastel,
                                letterSpacing: -0.5,
                              ),
                            ),
                            if (user != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                user.maskedPhone,
                                style: TextStyle(
                                  color: AppColors.textOnPastel
                                      .withValues(alpha: 0.7),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            _sheetGroup([
              _profileRow(
                icon: Icons.savings_outlined,
                label: 'Savings Vault',
                accent: AppColors.tertiaryAccent,
                onTap: () => _openVault(fromModal: true),
              ),
              _profileRow(
                icon: Icons.upload_file_rounded,
                label: 'Import Bank Statement',
                accent: AppColors.primaryAccent,
                onTap: () => _openStatementImport(fromModal: true),
              ),
              _profileRow(
                icon: Icons.category_outlined,
                label: 'Manage Categories',
                accent: AppColors.secondaryAccent,
                onTap: () => _openManageCategories(fromModal: true),
              ),
              _profileRow(
                icon: Icons.tune_rounded,
                label: 'Daily Baseline',
                accent: AppColors.primaryAccent,
                onTap: () => _openEditBaseline(fromModal: true),
              ),
              _profileRow(
                icon: Icons.person_outline_rounded,
                label: 'Profile',
                accent: AppColors.tertiaryAccent,
                onTap: _openEditProfile,
              ),
              _profileRow(
                icon: Icons.settings_outlined,
                label: 'Settings & Auto-Tracking',
                accent: AppColors.secondaryAccent,
                onTap: _openSettings,
              ),
            ]),
            const SizedBox(height: 14),
            _sheetGroup([
              _profileRow(
                icon: Icons.logout_rounded,
                label: 'Sign Out',
                accent: AppColors.danger,
                color: AppColors.danger,
                showChevron: false,
                onTap: _logout,
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _sheetGroup(List<Widget> rows) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.inputSurface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.hairline),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  thickness: 0.5,
                  indent: 62,
                  color: AppColors.hairline,
                ),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }

  Widget _profileRow({
    required IconData icon,
    required String label,
    required Color accent,
    required VoidCallback onTap,
    Color color = AppColors.textPrimary,
    bool showChevron = true,
  }) {
    return Pressable(
      scale: 0.985,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            IconBadge(icon: icon, color: accent, size: 34),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            if (showChevron)
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textMuted,
              ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  //  SCAFFOLD
  // =========================================================================

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleSpacing: 20,
      leadingWidth: 60,
      leading: Padding(
        padding: const EdgeInsets.only(left: 18),
        child: Pressable(
          scale: 0.9,
          onTap: _openProfileModal,
          child: Center(
            child: ValueListenableBuilder<MeModel?>(
              valueListenable: AuthRepository.instance.currentUser,
              builder: (context, user, _) => Container(
                width: 38,
                height: 38,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: AppColors.voltCardGradient,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.secondaryAccent.withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Container(
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.background,
                  ),
                  child: Text(
                    user?.initials ?? 'U',
                    style: AppText.displayFont(
                      fontSize: 12.5,
                      color: AppColors.secondaryAccent,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      title: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: _currentIndex == 0
            ? RichText(
                key: const ValueKey('brand'),
                text: TextSpan(
                  style: AppText.displayFont(fontSize: 22, letterSpacing: -0.4),
                  children: const [
                    TextSpan(
                      text: 'Spe',
                      style: TextStyle(color: AppColors.secondaryAccent),
                    ),
                    TextSpan(
                      text: 'n',
                      style: TextStyle(color: AppColors.tertiaryAccent),
                    ),
                    TextSpan(
                      text: 'dly',
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                  ],
                ),
              )
            : Text(
                _tabTitles[_currentIndex],
                key: ValueKey(_currentIndex),
                style: AppText.displayFont(fontSize: 24, letterSpacing: -0.7),
              ),
      ),
      actions: [
        if (_settings.hideBalances)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: RoundIconButton(
              filled: false,
              size: 38,
              icon: _revealBalance
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              color: AppColors.textMuted,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _revealBalance = !_revealBalance);
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 18),
          child: RoundIconButton(
            filled: false,
            size: 38,
            icon: _showCalendar
                ? Icons.calendar_today_rounded
                : Icons.calendar_month_outlined,
            color: _showCalendar
                ? AppColors.secondaryAccent
                : AppColors.textPrimary,
            onTap: () {
              HapticFeedback.selectionClick();
              if (_currentIndex != 0) {
                setState(() => _currentIndex = 0);
              }
              setState(() => _showCalendar = !_showCalendar);
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      extendBody: true,
      appBar: _buildAppBar(),
      body: Stack(
        children: [
          const Positioned.fill(
            child: AmbientGlow(
              primary: AppColors.tertiaryAccent,
              secondary: AppColors.primaryAccent,
            ),
          ),
          IndexedStack(
            index: _currentIndex,
            children: [
              _buildTodayTab(),
              const PassbookScreen(),
              LimitsScreen(
                dailyLimit: _dailyLimit,
                onEditBaseline: () => _openEditBaseline(fromModal: false),
              ),
              const SummaryScreen(),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _GlassDock(
        index: _currentIndex,
        onChanged: (i) {
          HapticFeedback.selectionClick();
          setState(() => _currentIndex = i);
        },
        onAdd: () {
          HapticFeedback.lightImpact();
          showQuickLogSheet(
            context,
            initialDate: _currentIndex == 0 ? _selectedDay : DateTime.now(),
          );
        },
      ),
    );
  }

  // =========================================================================
  //  TODAY TAB
  // =========================================================================

  Widget _buildTodayTab() {
    return ListenableBuilder(
      listenable: Listenable.merge([_settings, _repo]),
      builder: (context, _) {
        final width = MediaQuery.sizeOf(context).width;
        final hPad = width < 360 ? 16.0 : 20.0;

        final day = _selectedDay;
        final spent = _repo.totalOn(day);
        final txns = _repo.on(day);
        final limit = _dailyLimit;
        final remaining = math.max(0.0, limit - spent);
        final over = spent > limit;
        final ratio = limit > 0 ? (spent / limit).clamp(0.0, 1.0).toDouble() : 0.0;
        final barColor = over
            ? AppColors.danger
            : ratio > 0.75
                ? AppColors.warning
                : AppColors.primaryAccent;

        final now = DateTime.now();
        final monthSpent = _repo.all
            .where(
              (e) =>
                  e.isExpense &&
                  !e.isFixedBill &&
                  ExpenseCategories.countsAsExpense(e.category) &&
                  e.date.year == now.year &&
                  e.date.month == now.month,
            )
            .fold<double>(0.0, (sum, e) => sum + e.dailyBudgetImpact);

        final monthIncome = _repo.all
            .where(
              (e) =>
                  e.isIncome &&
                  e.date.year == now.year &&
                  e.date.month == now.month,
            )
            .fold<double>(0.0, (sum, e) => sum + e.amount);

        final heroText = _settings.maskedMoney(
          remaining,
          reveal: _revealBalance,
        );

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: RefreshIndicator(
              color: AppColors.secondaryAccent,
              backgroundColor: AppColors.inputSurface,
              onRefresh: () => _repo.load(force: true),
              child: CustomScrollView(
                controller: _scroll,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  // 1. Hero balance + spend meter
                  SliverToBoxAdapter(
                    child: Reveal(
                      index: 0,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(hPad + 4, 8, hPad + 4, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _isToday(day)
                                        ? 'Safe to spend today'
                                        : 'Safe to spend · ${_dayLabel(day)}',
                                    style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (!_isToday(day))
                                  Pressable(
                                    scale: 0.92,
                                    onTap: _goToToday,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.secondaryAccent
                                            .withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: const Text(
                                        'Today',
                                        style: TextStyle(
                                          color: AppColors.secondaryAccent,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 260),
                              transitionBuilder: (c, a) => FadeTransition(
                                opacity: a,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.15),
                                    end: Offset.zero,
                                  ).animate(a),
                                  child: c,
                                ),
                              ),
                              layoutBuilder: (current, previous) => Stack(
                                alignment: Alignment.centerLeft,
                                children: [...previous, ?current],
                              ),
                              child: FittedBox(
                                key: ValueKey('$heroText-$over'),
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  heroText,
                                  style: AppText.displayFont(
                                    fontSize: 46,
                                    color: over
                                        ? AppColors.danger
                                        : AppColors.textPrimary,
                                    letterSpacing: -1.6,
                                    tabular: true,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Stack(
                                children: [
                                  Container(
                                    height: 8,
                                    color: Colors.white.withValues(alpha: 0.07),
                                  ),
                                  TweenAnimationBuilder<double>(
                                    tween: Tween<double>(end: ratio),
                                    duration:
                                        const Duration(milliseconds: 600),
                                    curve: Curves.easeOutCubic,
                                    builder: (_, v, __) => FractionallySizedBox(
                                      widthFactor: v,
                                      child: Container(
                                        height: 8,
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              barColor.withValues(alpha: 0.65),
                                              barColor,
                                            ],
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: barColor
                                                  .withValues(alpha: 0.5),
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
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Text(
                                  '${_settings.maskedMoney(spent, reveal: _revealBalance)} spent',
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  'of ${_settings.maskedMoney(limit, reveal: _revealBalance)}',
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // 2. Pastel card carousel
                  SliverToBoxAdapter(
                    child: Reveal(
                      index: 1,
                      child: Column(
                        children: [
                          SizedBox(
                            height: 202,
                            child: PageView(
                              controller: _cardPageController,
                              physics: const BouncingScrollPhysics(),
                              padEnds: false,
                              clipBehavior: Clip.none,
                              children: [
                                _buildPastelPage(
                                  index: 0,
                                  leftMargin: hPad,
                                  gradientColors: AppColors.mintCardGradient,
                                  badge: 'DAILY ALLOWANCE',
                                  title: _isToday(day)
                                      ? 'Spent Today'
                                      : _dayLabel(day),
                                  amount: _settings.maskedMoney(
                                    spent,
                                    reveal: _revealBalance,
                                  ),
                                  footerLeft: over
                                      ? 'Over by ${_settings.maskedMoney(spent - limit, reveal: _revealBalance)}'
                                      : '${((limit > 0 ? (remaining / limit) : 0) * 100).round()}% left',
                                  footerRight:
                                      'Cap ${_settings.maskedMoney(limit, reveal: _revealBalance)}',
                                  icon: Icons.account_balance_wallet_outlined,
                                  onTap: () =>
                                      _openEditBaseline(fromModal: false),
                                ),
                                _buildPastelPage(
                                  index: 1,
                                  leftMargin: 12,
                                  gradientColors: AppColors.voltCardGradient,
                                  badge: 'THIS MONTH',
                                  title: 'Total Spends',
                                  amount: _settings.maskedMoney(
                                    monthSpent,
                                    reveal: _revealBalance,
                                  ),
                                  footerLeft:
                                      'Income +${_settings.maskedMoney(monthIncome, reveal: _revealBalance)}',
                                  footerRight: _months[now.month - 1],
                                  icon: Icons.trending_up_rounded,
                                  onTap: () =>
                                      setState(() => _currentIndex = 1),
                                ),
                                _buildPastelPage(
                                  index: 2,
                                  leftMargin: 12,
                                  rightMargin: hPad,
                                  gradientColors:
                                      AppColors.lavenderCardGradient,
                                  badge: 'SAVINGS VAULT',
                                  title: 'Ready to Lock',
                                  amount: _settings.maskedMoney(
                                    remaining,
                                    reveal: _revealBalance,
                                  ),
                                  footerLeft: 'Sweep unspent surplus',
                                  footerRight: 'Open →',
                                  icon: Icons.savings_outlined,
                                  onTap: _openVault,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var i = 0; i < 3; i++)
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 250),
                                  curve: Curves.easeOutCubic,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 3),
                                  width: _cardPage.round() == i ? 20 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: _cardPage.round() == i
                                        ? AppColors.secondaryAccent
                                        : Colors.white.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // 3. Optional calendar
                  SliverToBoxAdapter(
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _showCalendar
                          ? Padding(
                              padding: EdgeInsets.fromLTRB(hPad, 22, hPad, 8),
                              child: _buildCalendarStrip(),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                  ),

                  // 4. Quick access
                  SliverToBoxAdapter(
                    child: Reveal(
                      index: 2,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SectionLabel('Quick access'),
                            Row(
                              children: [
                                Expanded(
                                  child: _quickActionTile(
                                    label: 'Categories',
                                    icon: Icons.category_outlined,
                                    tint: AppColors.primaryAccent,
                                    onTap: () => _openManageCategories(),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _quickActionTile(
                                    label: 'Vault Goals',
                                    icon: Icons.star_outline_rounded,
                                    tint: AppColors.secondaryAccent,
                                    onTap: _openVault,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _quickActionTile(
                                    label: 'Analytics',
                                    icon: Icons.bar_chart_rounded,
                                    tint: AppColors.tertiaryAccent,
                                    onTap: () =>
                                        setState(() => _currentIndex = 3),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // 5. Section header
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(hPad + 4, 20, hPad, 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _isToday(day) ? 'Today' : _dayLabel(day),
                            style: AppText.displayFont(
                              fontSize: 22,
                              letterSpacing: -0.7,
                            ),
                          ),
                          Pressable(
                            scale: 0.94,
                            onTap: () => setState(() => _currentIndex = 1),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.inputSurface,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppColors.hairline),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Passbook',
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(width: 4),
                                  Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    size: 11,
                                    color: AppColors.textMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // 6. Transactions as floating cards
                  if (txns.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: hPad),
                        child: _buildEmptyState(),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      sliver: SliverList.separated(
                        itemCount: txns.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 16),
                        itemBuilder: (context, idx) =>
                            _buildFloatingTxnCard(txns[idx]),
                      ),
                    ),

                  const SliverToBoxAdapter(child: SizedBox(height: 130)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPastelPage({
    required int index,
    required List<Color> gradientColors,
    required String badge,
    required String title,
    required String amount,
    required String footerLeft,
    required String footerRight,
    required IconData icon,
    required VoidCallback onTap,
    double leftMargin = 0,
    double rightMargin = 0,
  }) {
    final delta = (_cardPage - index).clamp(-1.0, 1.0).toDouble();
    final rotateY = delta * 0.14;
    final scale = 1.0 - (delta.abs() * 0.045);

    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.0014)
        ..rotateY(rotateY)
        ..scale(scale, scale),
      child: Pressable(
        scale: 0.98,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: EdgeInsets.fromLTRB(leftMargin, 6, rightMargin, 22),
          child: PastelCard(
            colors: gradientColors,
            radius: 26,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      badge,
                      style: const TextStyle(
                        color: AppColors.textOnPastel,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.textOnPastel.withValues(alpha: 0.10),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        icon,
                        size: 18,
                        color: AppColors.textOnPastel.withValues(alpha: 0.82),
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppColors.textOnPastel.withValues(alpha: 0.72),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        amount,
                        style: AppText.displayFont(
                          fontSize: 30,
                          color: AppColors.textOnPastel,
                          letterSpacing: -0.9,
                          tabular: true,
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        footerLeft,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textOnPastel.withValues(alpha: 0.75),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      footerRight,
                      style: const TextStyle(
                        color: AppColors.textOnPastel,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickActionTile({
    required String label,
    required IconData icon,
    required Color tint,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: FloatingCard(
          tint: tint,
          radius: 22,
          float: false,
          maxTilt: 0,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(icon: icon, color: tint, size: 40),
              const SizedBox(height: 14),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCalendarStrip() {
    final expanded = _calendarFormat == CalendarFormat.month;

    return FloatingCard(
      tint: AppColors.secondaryAccent,
      radius: 26,
      float: false,
      maxTilt: 0,
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          TableCalendar<Expense>(
            firstDay: DateTime.utc(2020, 1, 1),
            lastDay: DateTime.utc(2030, 12, 31),
            focusedDay: _focusedDay,
            calendarFormat: _calendarFormat,
            startingDayOfWeek: _startingDay,
            rowHeight: 44,
            formatAnimationDuration: const Duration(milliseconds: 220),
            formatAnimationCurve: Curves.easeOutCubic,
            selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
            eventLoader: (day) => _repo.on(day),
            onDaySelected: (selectedDay, focusedDay) {
              HapticFeedback.selectionClick();
              setState(() {
                _selectedDay = selectedDay;
                _focusedDay = focusedDay;
              });
            },
            onPageChanged: (focusedDay) => _focusedDay = focusedDay,
            headerStyle: const HeaderStyle(
              formatButtonVisible: false,
              titleCentered: true,
              headerPadding: EdgeInsets.symmetric(vertical: 4),
              titleTextStyle: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              leftChevronIcon: Icon(
                Icons.chevron_left_rounded,
                size: 22,
                color: AppColors.textMuted,
              ),
              rightChevronIcon: Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: AppColors.textMuted,
              ),
            ),
            daysOfWeekStyle: const DaysOfWeekStyle(
              weekdayStyle: TextStyle(color: AppColors.textMuted, fontSize: 11),
              weekendStyle: TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
            calendarStyle: CalendarStyle(
              defaultTextStyle: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
              ),
              weekendTextStyle: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
              ),
              outsideTextStyle: TextStyle(
                color: AppColors.textMuted.withValues(alpha: 0.35),
                fontSize: 13,
              ),
              todayTextStyle: const TextStyle(
                color: AppColors.secondaryAccent,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
              todayDecoration: BoxDecoration(
                color: AppColors.secondaryAccent.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              selectedTextStyle: const TextStyle(
                color: AppColors.textOnPastel,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
              selectedDecoration: BoxDecoration(
                color: AppColors.secondaryAccent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.secondaryAccent.withValues(alpha: 0.45),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
            ),
            calendarBuilders: CalendarBuilders<Expense>(
              markerBuilder: (context, day, events) {
                if (events.isEmpty) return null;
                final over = _repo.totalOn(day) > _dailyLimit;
                return Positioned(
                  bottom: 4,
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: over ? AppColors.danger : AppColors.primaryAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                );
              },
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Pressable(
              scale: 0.94,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _calendarFormat =
                      expanded ? CalendarFormat.week : CalendarFormat.month;
                  _focusedDay = _selectedDay;
                });
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      expanded ? 'Week View' : 'Full Month',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return FloatingCard(
      tint: AppColors.primaryAccent,
      radius: 26,
      float: false,
      maxTilt: 0,
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
      margin: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.primaryAccent.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_rounded,
                size: 28,
                color: AppColors.primaryAccent,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Nothing logged for this day',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tap + below to add an entry, or import a statement.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
            if (_repo.all.isEmpty) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: 220,
                child: PrimaryActionButton(
                  label: 'Import Statement',
                  icon: Icons.upload_file_rounded,
                  color: AppColors.secondaryAccent,
                  height: 46,
                  onTap: _openStatementImport,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Individual floating transaction card (slab, rim light, scroll tilt).
  Widget _buildFloatingTxnCard(Expense e) {
    final meta = ExpenseCategories.of(e.category);
    final isInc = e.isIncome;
    final isExcluded = e.isMoved || !meta.countsAsExpense;

    final badgeBg = isInc
        ? AppColors.secondaryAccent
        : isExcluded
            ? AppColors.tertiaryAccent
            : AppColors.primaryAccent;

    final amountColor = isInc
        ? AppColors.secondaryAccent
        : isExcluded
            ? AppColors.textMuted
            : AppColors.textPrimary;

    final prefix = isInc ? '+ ' : (isExcluded ? '' : '- ');

    return Pressable(
      scale: 0.98,
      onTap: () => showRecategorizeSheet(context, e),
      child: FloatingCard(
        tint: badgeBg,
        radius: 22,
        float: false,
        maxTilt: 0.035,
        scrollController: _scroll,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(badgeBg, Colors.white, 0.25)!,
                    badgeBg,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: badgeBg.withValues(alpha: 0.35),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(
                isInc ? Icons.south_rounded : meta.icon,
                color: AppColors.textOnPastel,
                size: 21,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.merchant,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 15.5,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${e.category} · ${e.paymentModeLabel} · ${_formatTime(e.date)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '$prefix${_settings.money(e.amount)}',
              style: AppText.displayFont(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: amountColor,
                letterSpacing: -0.3,
                tabular: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
//  FLOATING GLASS DOCK (iOS-style tab bar with raised add button)
// ===========================================================================

class _GlassDock extends StatelessWidget {
  const _GlassDock({
    required this.index,
    required this.onChanged,
    required this.onAdd,
  });

  final int index;
  final ValueChanged<int> onChanged;
  final VoidCallback onAdd;

  static const _items = <(IconData, IconData, String)>[
    (Icons.home_outlined, Icons.home_rounded, 'Home'),
    (Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Passbook'),
    (Icons.donut_large_outlined, Icons.donut_large_rounded, 'Limits'),
    (Icons.insights_outlined, Icons.insights_rounded, 'Insights'),
  ];

  Widget _item(int i) {
    final selected = index == i;
    final color = selected ? AppColors.secondaryAccent : AppColors.textMuted;
    return Expanded(
      child: Pressable(
        scale: 0.9,
        onTap: () => onChanged(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              width: selected ? 54 : 34,
              height: 28,
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.secondaryAccent.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                selected ? _items[i].$2 : _items[i].$1,
                size: 22,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _items[i].$3,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, bottom > 0 ? bottom : 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SizedBox(
            height: 80,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 64,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(32),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 26,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(32),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xD915171E),
                            borderRadius: BorderRadius.circular(32),
                            border: Border.all(color: AppColors.glassBorder),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white.withValues(alpha: 0.06),
                                Colors.white.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            children: [
                              _item(0),
                              _item(1),
                              const SizedBox(width: 74),
                              _item(2),
                              _item(3),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  child: Pressable(
                    scale: 0.9,
                    onTap: onAdd,
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: AppColors.voltCardGradient,
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.45),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.secondaryAccent
                                .withValues(alpha: 0.45),
                            blurRadius: 22,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        size: 32,
                        color: AppColors.textOnPastel,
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
  }
}