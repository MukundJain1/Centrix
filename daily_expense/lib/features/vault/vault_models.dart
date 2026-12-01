class SavingsGoalItem {
  const SavingsGoalItem({
    required this.id,
    required this.title,
    required this.goalType,
    required this.iconKey,
    required this.colorHex,
    required this.targetAmount,
    required this.savedAmount,
    required this.remainingAmount,
    required this.progressPct,
    required this.milestoneReached,
    this.targetDate,
    this.daysLeft,
    this.requiredDailyPace,
    this.requiredMonthlyPace,
    this.pinLocked = false,
    this.isPrimary = false,
  });

  final String id;
  final String title;
  final String goalType;
  final String iconKey;
  final String colorHex;
  final double targetAmount;
  final double savedAmount;
  final double remainingAmount;
  final int progressPct;
  final int milestoneReached;
  final DateTime? targetDate;
  final int? daysLeft;
  final double? requiredDailyPace;
  final double? requiredMonthlyPace;
  final bool pinLocked;
  final bool isPrimary;

  factory SavingsGoalItem.fromJson(Map<String, dynamic> json) {
    final rawTargetDate = json['target_date'] as String?;
    return SavingsGoalItem(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Savings Goal',
      goalType: (json['goal_type'] as String?) ?? 'custom',
      iconKey: (json['icon_key'] as String?) ?? 'savings',
      colorHex: (json['color_hex'] as String?) ?? '#22D0B4',
      targetAmount: (json['target_amount'] as num?)?.toDouble() ?? 0,
      savedAmount: (json['saved_amount'] as num?)?.toDouble() ?? 0,
      remainingAmount: (json['remaining_amount'] as num?)?.toDouble() ?? 0,
      progressPct: (json['progress_pct'] as num?)?.toInt() ?? 0,
      milestoneReached: (json['milestone_reached'] as num?)?.toInt() ?? 0,
      targetDate:
          rawTargetDate != null ? DateTime.tryParse(rawTargetDate) : null,
      daysLeft: (json['days_left'] as num?)?.toInt(),
      requiredDailyPace: (json['required_daily_pace'] as num?)?.toDouble(),
      requiredMonthlyPace: (json['required_monthly_pace'] as num?)?.toDouble(),
      pinLocked: (json['pin_locked'] as bool?) ?? false,
      isPrimary: (json['is_primary'] as bool?) ?? false,
    );
  }
}

class VaultLedgerEntry {
  const VaultLedgerEntry({
    required this.id,
    required this.goalId,
    required this.goalTitle,
    required this.entryType,
    required this.amount,
    this.note,
    required this.occurredDate,
  });

  final String id;
  final String goalId;
  final String goalTitle;
  final String entryType;
  final double amount;
  final String? note;
  final DateTime occurredDate;

  bool get isWithdrawal => entryType == 'withdraw';

  factory VaultLedgerEntry.fromJson(Map<String, dynamic> json) {
    final rawDate = json['occurred_date'] as String?;
    return VaultLedgerEntry(
      id: (json['id'] as String?) ?? '',
      goalId: (json['goal_id'] as String?) ?? '',
      goalTitle: (json['goal_title'] as String?) ?? 'Goal',
      entryType: (json['entry_type'] as String?) ?? 'deposit',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      note: json['note'] as String?,
      occurredDate: rawDate != null
          ? (DateTime.tryParse(rawDate) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class VaultDashboardData {
  const VaultDashboardData({
    required this.totalVaultSaved,
    required this.savedThisMonth,
    this.todayDailyLimit,
    required this.todaySpent,
    required this.todayAvailableSurplus,
    required this.todayAlreadyLocked,
    required this.goals,
    required this.recentEntries,
  });

  final double totalVaultSaved;
  final double savedThisMonth;
  final double? todayDailyLimit;
  final double todaySpent;
  final double todayAvailableSurplus;
  final double todayAlreadyLocked;
  final List<SavingsGoalItem> goals;
  final List<VaultLedgerEntry> recentEntries;

  factory VaultDashboardData.fromJson(Map<String, dynamic> json) {
    return VaultDashboardData(
      totalVaultSaved: (json['total_vault_saved'] as num?)?.toDouble() ?? 0,
      savedThisMonth: (json['saved_this_month'] as num?)?.toDouble() ?? 0,
      todayDailyLimit: (json['today_daily_limit'] as num?)?.toDouble(),
      todaySpent: (json['today_spent'] as num?)?.toDouble() ?? 0,
      todayAvailableSurplus:
          (json['today_available_surplus'] as num?)?.toDouble() ?? 0,
      todayAlreadyLocked:
          (json['today_already_locked'] as num?)?.toDouble() ?? 0,
      goals: ((json['goals'] as List<dynamic>?) ?? [])
          .map((e) => SavingsGoalItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      recentEntries: ((json['recent_entries'] as List<dynamic>?) ?? [])
          .map((e) => VaultLedgerEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
