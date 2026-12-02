import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';
 
import '../../core/theme/colors.dart';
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

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static const _tabTitles = [
    'Today',
    'Passbook',
    'Limits',
    'Insights',
  ];

  @override
  void initState() {
    super.initState();
    _settings.setDailyLimit(_dailyLimit);
    _initDataAndFirstUsePrompt();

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
            builder: (_) => const StatementImportScreen(
              isOnboardingPrompt: true,
            ),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

  void _toggleCalendar() {
    setState(() {
      _calendarFormat = _calendarFormat == CalendarFormat.week
          ? CalendarFormat.month
          : CalendarFormat.week;
      _focusedDay = _selectedDay;
    });
  }

  void _goToToday() {
    final now = DateTime.now();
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

  void _openManageCategories() {
    Navigator.pop(context);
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

  void _openProfileModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => Material(
        color: AppColors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.sheetHandle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 24),
                ValueListenableBuilder<MeModel?>(
                  valueListenable: AuthRepository.instance.currentUser,
                  builder: (context, user, _) {
                    return Column(
                      children: [
                        CircleAvatar(
                          radius: 40,
                          backgroundColor: AppColors.inputSurface,
                          child: Text(
                            user?.initials ?? 'U',
                            style: const TextStyle(
                              color: AppColors.primaryAccent,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          user?.displayName ?? 'Complete your profile',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          user != null ? 'Phone: ${user.maskedPhone}' : '',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 28),
                ListTile(
                  leading: const Icon(
                    Icons.savings_outlined,
                    color: AppColors.primaryAccent,
                  ),
                  title: const Text(
                    'Savings Vault & Goals',
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.textMuted,
                  ),
                  onTap: () => _openVault(fromModal: true),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.upload_file_rounded,
                    color: AppColors.primaryAccent,
                  ),
                  title: const Text(
                    'Import Bank Statement',
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.textMuted,
                  ),
                  onTap: () => _openStatementImport(fromModal: true),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.category_outlined,
                    color: AppColors.primaryAccent,
                  ),
                  title: const Text(
                    'Manage Categories',
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.textMuted,
                  ),
                  onTap: _openManageCategories,
                ),
                ListTile(
                  leading: const Icon(
                    Icons.person_outline_rounded,
                    color: AppColors.primaryAccent,
                  ),
                  title: const Text(
                    'Edit Profile',
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.textMuted,
                  ),
                  onTap: _openEditProfile,
                ),
                ListTile(
                  leading: const Icon(
                    Icons.edit_note_rounded,
                    color: AppColors.primaryAccent,
                  ),
                  title: const Text(
                    'Edit Baseline',
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.textMuted,
                  ),
                  onTap: () => _openEditBaseline(fromModal: true),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.settings_rounded,
                    color: AppColors.primaryAccent,
                  ),
                  title: const Text(
                    'App Settings & Auto-Tracking',
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.textMuted,
                  ),
                  onTap: _openSettings,
                ),
                ListTile(
                  leading: const Icon(
                    Icons.logout_rounded,
                    color: AppColors.danger,
                  ),
                  title: const Text(
                    'Logout',
                    style: TextStyle(color: AppColors.danger),
                  ),
                  onTap: _logout,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _tabTitles[_currentIndex],
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Import Bank Statement',
            onPressed: _openStatementImport,
            icon: const Icon(
              Icons.upload_file_rounded,
              color: AppColors.primaryAccent,
            ),
          ),
          IconButton(
            tooltip: 'Savings Vault',
            onPressed: _openVault,
            icon: const Icon(
              Icons.savings_outlined,
              color: AppColors.primaryAccent,
            ),
          ),
          GestureDetector(
            onTap: _openProfileModal,
            child: Container(
              margin: const EdgeInsets.only(right: 20),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.primaryAccent, width: 2),
              ),
              child: ValueListenableBuilder<MeModel?>(
                valueListenable: AuthRepository.instance.currentUser,
                builder: (context, user, _) => CircleAvatar(
                  radius: 16,
                  backgroundColor: AppColors.inputSurface,
                  child: Text(
                    user?.initials ?? 'U',
                    style: const TextStyle(
                      color: AppColors.primaryAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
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
      floatingActionButton: FloatingActionButton(
        onPressed: () => showQuickLogSheet(
          context,
          initialDate: _currentIndex == 0 ? _selectedDay : DateTime.now(),
        ),
        backgroundColor: AppColors.primaryAccent,
        foregroundColor: AppColors.background,
        elevation: 4,
        shape: const CircleBorder(),
        child: const Icon(Icons.add_rounded, size: 28),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        color: AppColors.inputSurface,
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        padding: EdgeInsets.zero,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              _navItem(0, Icons.today_rounded, 'Today'),
              _navItem(1, Icons.menu_book_rounded, 'Passbook'),
              const SizedBox(width: 48),
              _navItem(2, Icons.speed_rounded, 'Limits'),
              _navItem(3, Icons.insights_rounded, 'Insights'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label) {
    final selected = _currentIndex == index;
    final color = selected ? AppColors.primaryAccent : AppColors.textMuted;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _currentIndex = index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTodayTab() {
    return ListenableBuilder(
      listenable: Listenable.merge([_settings, _repo]),
      builder: (context, _) {
        final width = MediaQuery.sizeOf(context).width;
        final hPad = width < 360 ? 16.0 : 20.0;

        final day = _selectedDay;
        final spent = _repo.totalOn(day);
        final txns = _repo.on(day);

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                Padding(
                  padding: EdgeInsets.all(hPad),
                  child: _buildBudgetCard(day, spent),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  child: _buildCalendar(),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Transactions',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        _isToday(day) ? 'Today' : _dayLabel(day),
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (txns.isEmpty)
                  _buildEmptyState(hPad)
                else
                  for (final e in txns)
                    Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 12),
                      child: _buildTransactionTile(e),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBudgetCard(DateTime day, double spent) {
    final limit = _dailyLimit;
    final remaining = limit - spent;
    final shown = remaining < 0 ? 0.0 : remaining;
    final progress =
        limit > 0 ? (shown / limit).clamp(0.0, 1.0).toDouble() : 0.0;
    final usedPct = limit > 0 ? spent / limit * 100 : 0.0;

    final over = spent > limit;
    final warn = _settings.budgetAlerts &&
        !over &&
        spent > 0 &&
        usedPct >= _settings.alertThreshold;

    final barColor = over || progress <= 0
        ? AppColors.danger
        : warn
            ? AppColors.warning
            : AppColors.primaryAccent;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.inputSurface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _isToday(day)
                    ? 'Remaining Today'
                    : 'Remaining on ${_dayLabel(day)}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 14,
                ),
              ),
              if (_settings.hideBalances)
                GestureDetector(
                  onTap: () => setState(() => _revealBalance = !_revealBalance),
                  child: Icon(
                    _revealBalance
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _settings.maskedMoney(shown, reveal: _revealBalance),
              style: TextStyle(
                color: over ? AppColors.danger : AppColors.primaryAccent,
                fontSize: 36,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Spent ${_settings.maskedMoney(spent, reveal: _revealBalance)} of ${_settings.maskedMoney(limit, reveal: _revealBalance)}',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColors.background,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: (over || warn)
                ? Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Row(
                      children: [
                        Icon(
                          over
                              ? Icons.error_outline
                              : Icons.warning_amber_rounded,
                          size: 16,
                          color: over ? AppColors.danger : AppColors.warning,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            over
                                ? 'Over budget by ${_settings.maskedMoney(spent - limit, reveal: _revealBalance)}'
                                : "You've used ${usedPct.round()}% of this day's budget",
                            style: TextStyle(
                              color:
                                  over ? AppColors.danger : AppColors.warning,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _buildCalendar() {
    final expanded = _calendarFormat == CalendarFormat.month;
    final notToday = !_isToday(_selectedDay);

    return Column(
      children: [
        TableCalendar<Expense>(
          firstDay: DateTime.utc(2020, 1, 1),
          lastDay: DateTime.utc(2030, 12, 31),
          focusedDay: _focusedDay,
          calendarFormat: _calendarFormat,
          startingDayOfWeek: _startingDay,
          rowHeight: 46,
          formatAnimationDuration: const Duration(milliseconds: 250),
          formatAnimationCurve: Curves.easeInOut,
          selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
          eventLoader: (day) => _repo.on(day),
          onDaySelected: (selectedDay, focusedDay) {
            setState(() {
              _selectedDay = selectedDay;
              _focusedDay = focusedDay;
            });
          },
          onPageChanged: (focusedDay) => _focusedDay = focusedDay,
          headerStyle: const HeaderStyle(
            formatButtonVisible: false,
            titleCentered: true,
            titleTextStyle: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
            leftChevronIcon: Icon(
              Icons.chevron_left,
              color: AppColors.textMuted,
            ),
            rightChevronIcon: Icon(
              Icons.chevron_right,
              color: AppColors.textMuted,
            ),
          ),
          daysOfWeekStyle: const DaysOfWeekStyle(
            weekdayStyle: TextStyle(color: AppColors.textMuted),
            weekendStyle: TextStyle(color: AppColors.textMuted),
          ),
          calendarStyle: CalendarStyle(
            defaultTextStyle: const TextStyle(color: AppColors.textPrimary),
            weekendTextStyle: const TextStyle(color: AppColors.textPrimary),
            outsideTextStyle: TextStyle(
              color: AppColors.textMuted.withValues(alpha: 0.4),
            ),
            todayTextStyle: const TextStyle(color: AppColors.textPrimary),
            todayDecoration: BoxDecoration(
              color: AppColors.primaryAccent.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            selectedTextStyle: const TextStyle(
              color: AppColors.background,
              fontWeight: FontWeight.bold,
            ),
            selectedDecoration: const BoxDecoration(
              color: AppColors.primaryAccent,
              shape: BoxShape.circle,
            ),
          ),
          calendarBuilders: CalendarBuilders<Expense>(
            markerBuilder: (context, day, events) {
              if (events.isEmpty) return null;
              final over = _repo.totalOn(day) > _dailyLimit;
              return Positioned(
                bottom: 4,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: over ? AppColors.danger : AppColors.primaryAccent,
                    shape: BoxShape.circle,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: AnimatedOpacity(
                  opacity: notToday ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: IgnorePointer(
                    ignoring: !notToday,
                    child: TextButton(
                      onPressed: _goToToday,
                      child: const Text(
                        'Today',
                        style: TextStyle(color: AppColors.primaryAccent),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Material(
              color: AppColors.inputSurface,
              shape: StadiumBorder(
                side: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: _toggleCalendar,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        expanded ? 'Week' : 'Month',
                        style: const TextStyle(
                          color: AppColors.primaryAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 250),
                        child: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: AppColors.primaryAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Expanded(child: SizedBox()),
          ],
        ),
      ],
    );
  }

  Widget _buildEmptyState(double hPad) {
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 24),
      child: Column(
        children: [
          const Icon(
            Icons.self_improvement_rounded,
            size: 44,
            color: AppColors.textMuted,
          ),
          const SizedBox(height: 10),
          const Text(
            'No entries yet',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Tap + below to log cash, income or a transfer.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          if (_repo.all.isEmpty) ...[
            const SizedBox(height: 20),
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _openStatementImport,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColors.primaryAccent.withValues(alpha: 0.32),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.primaryAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.upload_file_rounded,
                        color: AppColors.primaryAccent,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Import bank statement',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Upload PDF, CSV, or Excel to see past trends instantly.',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.primaryAccent,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTransactionTile(Expense e) {
    final meta = ExpenseCategories.of(e.category);
    final isInc = e.isIncome;
    final isExcluded = e.isMoved || !meta.countsAsExpense;

    final amountColor = isInc
        ? AppColors.success
        : isExcluded
            ? AppColors.warning
            : AppColors.danger;
    final prefix = isInc ? '+' : (isExcluded ? '' : '-');

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => showRecategorizeSheet(context, e),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.inputSurface.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (isInc ? AppColors.success : meta.color)
                    .withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isInc ? Icons.south_west_rounded : meta.icon,
                color: isInc ? AppColors.success : meta.color,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.merchant,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${isInc ? 'Income' : e.category} • ${_formatTime(e.date)}',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          e.paymentModeLabel,
                          style: const TextStyle(
                            color: AppColors.secondaryAccent,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!isInc && isExcluded)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Excluded',
                            style: TextStyle(
                              color: AppColors.warning,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$prefix${_settings.money(e.amount)}',
              style: TextStyle(
                color: amountColor,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
