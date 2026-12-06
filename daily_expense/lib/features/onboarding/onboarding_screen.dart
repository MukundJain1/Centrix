import 'package:flutter/cupertino.dart'
    show
        CupertinoActivityIndicator,
        CupertinoAlertDialog,
        CupertinoDialogAction,
        showCupertinoDialog;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import '../../core/widgets/ios_kit.dart';
import '../settings/app_settings.dart';
import 'baseline_snapshot.dart';
import 'budget_storage.dart';
import 'cycle_setup_screen.dart';
import 'data/baseline_repository.dart';
import 'widgets/budget_summary_bar.dart';

class BudgetItem {
  final TextEditingController nameController;
  final TextEditingController amountController;

  BudgetItem({String name = '', String amount = ''})
      : nameController = TextEditingController(text: name),
        amountController = TextEditingController(text: amount);

  void dispose() {
    nameController.dispose();
    amountController.dispose();
  }
}

class BudgetCategory {
  BudgetCategory({
    required String title,
    this.isIncome = false,
    this.isCustom = false,
    List<BudgetItem>? items,
    this.suggestions = const [],
  })  : titleController = TextEditingController(text: title),
        items = items ?? [];

  final TextEditingController titleController;
  final bool isIncome;
  final bool isCustom;
  final List<BudgetItem> items;
  final List<String> suggestions;

  String get title => titleController.text.trim();

  double get totalAmount {
    return items.fold<double>(0.0, (sum, item) {
      return sum + (double.tryParse(item.amountController.text) ?? 0);
    });
  }

  void dispose() {
    titleController.dispose();
    for (final item in items) {
      item.dispose();
    }
  }
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.isEditing = false});

  final bool isEditing;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  String _selectedCurrency = '₹';
  final List<String> _currencies = ['₹', '\$', '€', '£'];
  static const Map<String, String> _currencyLabels = {
    '₹': '₹  INR',
    '\$': '\$  USD',
    '€': '€  EUR',
    '£': '£  GBP',
  };

  List<BudgetCategory> _categories = [];

  String? _saveError;
  bool _saving = false;
  bool _loadingSaved = false;
  String _initialJson = '';
  String? _loadError;

  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _offset = ValueNotifier<double>(0);

  static const Map<String, List<String>> _suggestionMap = {
    'Monthly Income': ["Salary", "Freelance", "Business", "Rental Income"],
    'Housing': ["Rent", "Maintenance", "Property Tax"],
    'EMIs & Loans': ["Car Loan", "Bike Loan", "Home Loan", "Personal Loan"],
    'Utilities & Subscriptions': [
      "Electricity",
      "Water",
      "Netflix",
      "Prime",
      "Gym",
      "Mobile Recharge",
    ],
    'Fees & Others': ["School Fees", "Tuition", "Groceries", "Fuel"],
  };

  static List<String> _suggestionsFor(String title) =>
      _suggestionMap[title] ?? const [];

  List<BudgetCategory> _defaultCategories() => [
        BudgetCategory(
          title: "Monthly Income",
          isIncome: true,
          suggestions: _suggestionsFor("Monthly Income"),
        ),
        BudgetCategory(
          title: "Housing",
          suggestions: _suggestionsFor("Housing"),
        ),
        BudgetCategory(
          title: "EMIs & Loans",
          suggestions: _suggestionsFor("EMIs & Loans"),
        ),
        BudgetCategory(
          title: "Utilities & Subscriptions",
          suggestions: _suggestionsFor("Utilities & Subscriptions"),
        ),
        BudgetCategory(
          title: "Fees & Others",
          suggestions: _suggestionsFor("Fees & Others"),
        ),
      ];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.hasClients) _offset.value = _scroll.offset;
    });
    _categories = _defaultCategories();
    _categories[0].items.add(_createItem("Salary"));

    if (widget.isEditing) {
      _loadingSaved = true;
      _loadSaved();
    } else {
      _initialJson = _snapshot().encode();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    for (final category in _categories) {
      category.dispose();
    }
    super.dispose();
  }

  // =========================================================================
  //  LOGIC (unchanged behaviour)
  // =========================================================================

  BaselineSnapshot _snapshot() {
    return BaselineSnapshot(
      currency: _selectedCurrency,
      categories: [
        for (final c in _categories)
          CategorySnapshot(
            title: c.title,
            isIncome: c.isIncome,
            isCustom: c.isCustom,
            items: [
              for (final i in c.items)
                ItemSnapshot(
                  name: i.nameController.text.trim(),
                  amount: i.amountController.text.trim(),
                ),
            ],
          ),
      ],
    );
  }

  bool get _isDirty =>
      widget.isEditing &&
      !_loadingSaved &&
      _snapshot().encode() != _initialJson;

  BudgetCategory _fromSnapshot(CategorySnapshot c) {
    final category = BudgetCategory(
      title: c.title,
      isIncome: c.isIncome,
      isCustom: c.isCustom,
      suggestions: c.isCustom ? const [] : _suggestionsFor(c.title),
    );
    for (final i in c.items) {
      category.items.add(_createItem(i.name, amount: i.amount));
    }
    return category;
  }

  Future<bool?> _confirmDiscard() {
    return showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Discard changes?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('Your edits have not been saved.'),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
  }

  double get _totalIncome => _categories
      .where((c) => c.isIncome)
      .fold<double>(0.0, (sum, c) => sum + c.totalAmount);

  double get _totalExpenses => _categories
      .where((c) => !c.isIncome)
      .fold<double>(0.0, (sum, c) => sum + c.totalAmount);

  double get _surplus => _totalIncome - _totalExpenses;

  int get _daysInMonth {
    final now = DateTime.now();
    return DateUtils.getDaysInMonth(now.year, now.month);
  }

  double get _dailyBudget => _surplus <= 0 ? 0 : _surplus / _daysInMonth;

  BudgetItem _createItem(String name, {String amount = ''}) {
    final item = BudgetItem(name: name, amount: amount);
    item.amountController.addListener(_onAmountChanged);
    return item;
  }

  void _onAmountChanged() {
    if (!mounted) return;
    setState(() => _saveError = null);
  }

  void _addItem(BudgetCategory category, String name) {
    HapticFeedback.selectionClick();
    setState(() => category.items.add(_createItem(name)));
  }

  void _removeItem(BudgetCategory category, BudgetItem item) {
    HapticFeedback.lightImpact();
    setState(() => category.items.remove(item));
    WidgetsBinding.instance.addPostFrameCallback((_) => item.dispose());
  }

  void _removeCategory(BudgetCategory category) {
    HapticFeedback.lightImpact();
    setState(() => _categories.remove(category));
    WidgetsBinding.instance.addPostFrameCallback((_) => category.dispose());
  }

  void _addCustomCategory() {
    HapticFeedback.selectionClick();
    setState(() {
      _categories.add(BudgetCategory(title: '', isCustom: true));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _loadSaved() async {
    setState(() {
      _loadingSaved = true;
      _loadError = null;
    });

    try {
      final saved = await BaselineRepository.instance.load();
      if (!mounted) return;

      if (saved != null) {
        await BudgetStorage.saveBaseline(saved);
        if (!mounted) return;
      }

      setState(() {
        if (saved != null && saved.categories.isNotEmpty) {
          final old = _categories;
          _categories = saved.categories.map(_fromSnapshot).toList();
          if (_currencies.contains(saved.currency)) {
            _selectedCurrency = saved.currency;
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            for (final c in old) {
              c.dispose();
            }
          });
        }
        _loadingSaved = false;
        _initialJson = _snapshot().encode();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSaved = false;
        _loadError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingSaved = false;
        _loadError =
            'Unable to fetch your saved baseline. Check your connection and try again.';
      });
    }
  }

  Future<void> _saveAndContinue() async {
    FocusScope.of(context).unfocus();

    if (_totalIncome <= 0) {
      HapticFeedback.heavyImpact();
      setState(
        () => _saveError = 'Add at least one income amount to continue.',
      );
      return;
    }
    if (_surplus <= 0) {
      HapticFeedback.heavyImpact();
      setState(() {
        _saveError = 'Reduce expenses or add income to get a daily budget.';
      });
      return;
    }

    setState(() {
      _saveError = null;
      _saving = true;
    });

    final dailyLimit = _dailyBudget;
    final snapshot = _snapshot();

    final BaselineResult result;
    try {
      result = await BaselineRepository.instance.save(snapshot);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(context, e.message);
      return;
    }

    final effectiveDailyLimit = result.dailyLimit ?? dailyLimit;

    await BudgetStorage.save(
      dailyLimit: effectiveDailyLimit,
      currency: _selectedCurrency,
      baseline: snapshot,
      monthlySurplus: result.monthlySurplus ?? _surplus,
    );
    AppSettings.instance.setCurrency(_selectedCurrency);

    if (!mounted) return;
    HapticFeedback.mediumImpact();

    if (widget.isEditing) {
      Navigator.pop(context, effectiveDailyLimit);
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CycleSetupScreen(
            monthlySurplus: result.monthlySurplus ?? _surplus,
            currency: _selectedCurrency,
          ),
        ),
      );
    }
  }

  // =========================================================================
  //  UI
  // =========================================================================

  IconData _iconFor(BudgetCategory c) {
    if (c.isCustom) return Icons.dashboard_customize_rounded;
    switch (c.title) {
      case 'Monthly Income':
        return Icons.payments_rounded;
      case 'Housing':
        return Icons.home_rounded;
      case 'EMIs & Loans':
        return Icons.account_balance_rounded;
      case 'Utilities & Subscriptions':
        return Icons.bolt_rounded;
      case 'Fees & Others':
        return Icons.receipt_long_rounded;
      default:
        return Icons.category_rounded;
    }
  }

  Color _accentFor(BudgetCategory c) {
    if (c.isIncome) return AppColors.primaryAccent;
    if (c.isCustom) return AppColors.secondaryAccent;
    return AppColors.tertiaryAccent;
  }

  Widget _buildLoadErrorState(double hPad) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: FloatingCard(
            tint: AppColors.danger,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.cloud_off_rounded,
                    color: AppColors.danger,
                    size: 30,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  "Couldn't load baseline",
                  textAlign: TextAlign.center,
                  style: AppText.displayFont(fontSize: 20),
                ),
                const SizedBox(height: 8),
                Text(
                  _loadError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                PrimaryActionButton(
                  label: 'Try again',
                  icon: Icons.refresh_rounded,
                  color: AppColors.secondaryAccent,
                  onTap: _loadSaved,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.isEditing) ...[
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
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      width: i == 0 ? 16 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: AppColors.primaryAccent
                            .withValues(alpha: i == 0 ? 1 : 0.4),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  const SizedBox(width: 4),
                  const Text(
                    'STEP 1 OF 2',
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
            widget.isEditing ? 'Edit Baseline' : 'Financial Baseline',
            style: AppText.displayFont(fontSize: 34, letterSpacing: -1.1),
          ),
          const SizedBox(height: 8),
          Text(
            widget.isEditing
                ? "Update your monthly income or fixed bills. Your safe daily allowance recalculates automatically."
                : "Add your monthly income and fixed bills. Remove any sections that don't apply.",
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textMuted,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrencyCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.inputSurface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.secondaryAccent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.currency_exchange_rounded,
                  size: 16,
                  color: AppColors.secondaryAccent,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'Currency',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SlidingSegmented<String>(
            value: _selectedCurrency,
            options: {
              for (final c in _currencies) c: _currencyLabels[c] ?? c,
            },
            onChanged: (v) {
              HapticFeedback.selectionClick();
              setState(() => _selectedCurrency = v);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBody(double hPad) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final topPad = MediaQuery.paddingOf(context).top + GlassTopBar.height;

    return Column(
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
                padding: EdgeInsets.fromLTRB(hPad, topPad, hPad, 28),
                children: [
                  Reveal(index: 0, child: _buildHeader()),
                  const SizedBox(height: 20),
                  Reveal(index: 1, child: _buildCurrencyCard()),
                  const SizedBox(height: 24),
                  for (var i = 0; i < _categories.length; i++)
                    _buildCategorySection(_categories[i], i),
                  Reveal(
                    index: _categories.length + 2,
                    child: Pressable(
                      onTap: _addCustomCategory,
                      child: Container(
                        height: 62,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.03),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: AppColors.secondaryAccent
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.add_circle_outline_rounded,
                              color: AppColors.secondaryAccent,
                              size: 21,
                            ),
                            SizedBox(width: 8),
                            Text(
                              "Add Custom Category",
                              style: TextStyle(
                                color: AppColors.secondaryAccent,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        BudgetSummaryBar(
          dailyBudget: _dailyBudget,
          surplus: _surplus,
          currency: _selectedCurrency,
          message: _saveError ??
              (_surplus < 0
                  ? 'Your expenses are higher than your income.'
                  : null),
          showButton: !keyboardOpen,
          loading: _saving,
          buttonLabel:
              widget.isEditing ? 'Save changes' : 'Save & continue',
          onSave: _saveAndContinue,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (discard == true && mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            const Positioned.fill(child: AmbientGlow()),
            Positioned.fill(
              child: _loadingSaved
                  ? const Center(child: CupertinoActivityIndicator(radius: 14))
                  : _loadError != null
                      ? _buildLoadErrorState(hPad)
                      : _buildBody(hPad),
            ),
            GlassTopBar(
              title: widget.isEditing ? 'Edit Baseline' : 'Financial Baseline',
              offset: _offset,
              onBack: widget.isEditing
                  ? () => Navigator.of(context).maybePop()
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategorySection(BudgetCategory category, int index) {
    final used = category.items
        .map((i) => i.nameController.text.trim().toLowerCase())
        .toSet();
    final chips = category.suggestions
        .where((s) => !used.contains(s.toLowerCase()))
        .toList();
    final accent = _accentFor(category);
    final count = category.items.length;

    return Reveal(
      key: ObjectKey(category),
      index: index < 5 ? index + 2 : 0,
      child: FloatingCard(
        tint: accent,
        phase: (index * 0.23) % 1.0,
        scrollController: _scroll,
        margin: const EdgeInsets.only(bottom: 26),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        accent.withValues(alpha: 0.30),
                        accent.withValues(alpha: 0.12),
                      ],
                    ),
                    border: Border.all(color: accent.withValues(alpha: 0.35)),
                  ),
                  child: Icon(_iconFor(category), color: accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (category.isCustom)
                        _buildTitleField(category)
                      else
                        Text(
                          category.title.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: accent,
                            letterSpacing: 1.3,
                          ),
                        ),
                      const SizedBox(height: 3),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: category.totalAmount),
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, __) => Text(
                          "$_selectedCurrency ${v.toStringAsFixed(0)}",
                          style: AppText.displayFont(
                            fontSize: 26,
                            letterSpacing: -0.9,
                            tabular: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _RoundIconButton(
                      icon: Icons.delete_outline_rounded,
                      color: AppColors.textMuted,
                      onTap: () => _removeCategory(category),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      count == 1 ? '1 item' : '$count items',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(
                children: [
                  for (final item in category.items)
                    _PopIn(
                      key: ObjectKey(item),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: _buildItemTextField(
                                hint: "Name",
                                controller: item.nameController,
                                isNumber: false,
                                accent: accent,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: _buildItemTextField(
                                hint: "Amount",
                                controller: item.amountController,
                                isNumber: true,
                                accent: accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _RoundIconButton(
                              icon: Icons.close_rounded,
                              color: AppColors.danger,
                              size: 30,
                              onTap: () => _removeItem(category, item),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (chips.isNotEmpty) ...[
              const SizedBox(height: 2),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final suggestion in chips)
                    _SuggestionChip(
                      label: suggestion,
                      accent: accent,
                      onTap: () => _addItem(category, suggestion),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Pressable(
              scale: 0.98,
              onTap: () => _addItem(category, ""),
              child: Container(
                height: 46,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: accent.withValues(alpha: 0.28)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_rounded, color: accent, size: 20),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        category.isCustom || category.title.isEmpty
                            ? "Add item"
                            : "Add ${category.title.toLowerCase()} item",
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: accent,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTitleField(BudgetCategory category) {
    return TextField(
      controller: category.titleController,
      textCapitalization: TextCapitalization.words,
      inputFormatters: [LengthLimitingTextInputFormatter(30)],
      cursorColor: AppColors.secondaryAccent,
      onChanged: (_) => setState(() {}),
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: AppColors.secondaryAccent,
        letterSpacing: 1.3,
      ),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: 'CATEGORY NAME',
        hintStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: AppColors.secondaryAccent.withValues(alpha: 0.5),
          letterSpacing: 1.3,
        ),
        suffixIcon: const Icon(
          Icons.edit_outlined,
          size: 14,
          color: AppColors.textMuted,
        ),
        suffixIconConstraints: const BoxConstraints(minWidth: 24),
      ),
    );
  }

  Widget _buildItemTextField({
    required String hint,
    required TextEditingController controller,
    required bool isNumber,
    required Color accent,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.hairline),
    );

    return TextField(
      controller: controller,
      keyboardType: isNumber
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      textCapitalization:
          isNumber ? TextCapitalization.none : TextCapitalization.words,
      inputFormatters: isNumber
          ? [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
              LengthLimitingTextInputFormatter(12),
            ]
          : null,
      style: AppText.displayFont(
        fontSize: 15,
        fontWeight: isNumber ? FontWeight.w700 : FontWeight.w500,
        letterSpacing: -0.2,
        tabular: isNumber,
      ),
      cursorColor: accent,
      onChanged: isNumber ? null : (_) => setState(() {}),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: Colors.black.withValues(alpha: 0.30),
        hintText: hint,
        hintStyle: TextStyle(
          color: AppColors.textMuted.withValues(alpha: 0.75),
          fontWeight: FontWeight.w400,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        prefixText: isNumber ? "$_selectedCurrency " : null,
        prefixStyle: TextStyle(
          color: accent,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent.withValues(alpha: 0.75), width: 1.4),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Small private widgets
// ---------------------------------------------------------------------------

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.color,
    required this.onTap,
    this.size = 34,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.88,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: size * 0.55, color: color),
      ),
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({
    required this.label,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.93,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_rounded, size: 14, color: accent),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fades + scales a freshly added row in.
class _PopIn extends StatelessWidget {
  const _PopIn({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 8),
          child: Transform.scale(scale: 0.97 + 0.03 * t, child: c),
        ),
      ),
      child: child,
    );
  }
}