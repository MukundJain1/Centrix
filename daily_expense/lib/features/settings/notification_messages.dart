// lib/features/settings/notification_messages.dart
//
// Message bank for notifications. Every tone (playful / friendly / direct) has
// many variants per event, so users don't see the same line again and again.
//
// Placeholders:
//   {merchant} {category} {amt} {left} {spent} {limit} {over}
//   {pct} {count} {streak}
//
// - Templates whose placeholders can't be filled are skipped automatically.
// - When "hide amounts" is on, every template with a money placeholder
//   ({amt} {left} {spent} {limit} {over}) is skipped, so nothing leaks.
// - A recent-history queue (persisted) stops the same message repeating.

import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart' show NotificationTone;

enum NotifEvent {
  spend,
  income,
  budgetAlert,
  overBudget,
  dailyReminder,
  zeroSpend,
  streak,
}

/// Everything a message might want to mention. All fields are optional.
class NotifContext {
  const NotifContext({
    this.merchant,
    this.category,
    this.amount = 0,
    this.remaining,
    this.spent,
    this.limit,
    this.thresholdPct,
    this.spendCount,
    this.streakDays,
    this.hour,
  });

  final String? merchant;
  final String? category;
  final double amount;

  /// Money left in today's budget.
  final double? remaining;

  /// Money spent so far today (including this spend).
  final double? spent;
  final double? limit;
  final int? thresholdPct;

  /// Number of spends logged today (including this one).
  final int? spendCount;
  final int? streakDays;

  /// Local hour 0-23 (defaults to now).
  final int? hour;

  bool get isBig => limit != null && limit! > 0 && amount >= limit! * 0.4;
  bool get isSmall =>
      limit != null && limit! > 0 && amount > 0 && amount <= limit! * 0.05;
  bool get isLate {
    final h = hour ?? DateTime.now().hour;
    return h >= 23 || h < 5;
  }

  bool get isOver => spent != null && limit != null && spent! > limit!;
}

class NotificationMessageBank {
  NotificationMessageBank._();
  static final NotificationMessageBank instance = NotificationMessageBank._();

  static const _prefsKey = 'st_msg_recent';
  static final RegExp _token = RegExp(r'\{(\w+)\}');

  final Random _rng = Random();
  final Map<String, List<String>> _recent = {};
  Future<void>? _loading;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_prefsKey);
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      map.forEach((k, v) {
        _recent[k] = (v as List).cast<String>().toList();
      });
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_prefsKey, jsonEncode(_recent));
    } catch (_) {}
  }

  /// Total number of message variants for a tone.
  int variantCount(NotificationTone tone) =>
      _bank[tone]!.values.fold<int>(0, (s, l) => s + l.length);

  /// Whole bank as plain JSON (e.g. to sync to native Android).
  Map<String, Map<String, List<String>>> export() => {
        for (final t in NotificationTone.values) t.name: _bank[t]!,
      };

  // -------------------------------------------------------------------------
  //  Compose
  // -------------------------------------------------------------------------

  /// Builds the notification text.
  ///
  /// [variety] false → always the first ("classic") message.
  /// [remember] false → do not touch the repeat history (used by previews).
  /// [seed] makes the pick deterministic (used by previews).
  String compose(
    NotifEvent event,
    NotifContext ctx, {
    required NotificationTone tone,
    required bool hideAmounts,
    required bool variety,
    required String Function(double) money,
    bool remember = true,
    int? seed,
  }) {
    final pools = _bank[tone]!;
    final values = _values(ctx, money, hideAmounts);

    final entries = <_Entry>[];
    for (final key in _poolKeys(event, ctx)) {
      final list = pools[key];
      if (list == null) continue;
      final weight =
          (key == 'spend.big' || key == 'spend.late' || key == 'spend.small')
              ? 2
              : 1;
      for (var i = 0; i < list.length; i++) {
        if (!_usable(list[i], values)) continue;
        for (var w = 0; w < weight; w++) {
          entries.add(_Entry('$key#$i', list[i]));
        }
      }
    }
    if (entries.isEmpty) return _fallback(event);
    if (!variety) return _render(entries.first.text, values);

    final recentKey = '${tone.name}|${event.name}';
    final recent = remember
        ? (_recent[recentKey] ??= <String>[])
        : (_recent[recentKey] ?? const <String>[]);

    var fresh = entries.where((e) => !recent.contains(e.id)).toList();
    if (fresh.isEmpty) {
      if (remember) recent.clear();
      fresh = entries;
    }

    final rng = seed != null ? Random(seed) : _rng;
    final pick = fresh[rng.nextInt(fresh.length)];

    if (remember) {
      recent.add(pick.id);
      final unique = entries.map((e) => e.id).toSet().length;
      final keep = max(1, min(10, unique - 1));
      while (recent.length > keep) {
        recent.removeAt(0);
      }
      _persist();
    }
    return _render(pick.text, values);
  }

  // -------------------------------------------------------------------------
  //  Internals
  // -------------------------------------------------------------------------

  List<String> _poolKeys(NotifEvent e, NotifContext c) {
    switch (e) {
      case NotifEvent.spend:
        final bucket = _bucket(c.category);
        return [
          'spend.generic',
          if (bucket != null) 'spend.$bucket',
          if (c.isBig) 'spend.big',
          if (c.isSmall && !c.isBig) 'spend.small',
          if (c.isLate) 'spend.late',
        ];
      case NotifEvent.income:
        return ['income'];
      case NotifEvent.budgetAlert:
        return ['budget'];
      case NotifEvent.overBudget:
        return ['over'];
      case NotifEvent.dailyReminder:
        return [c.isOver ? 'remindOver' : 'remindOk'];
      case NotifEvent.zeroSpend:
        return ['zero'];
      case NotifEvent.streak:
        return ['streak'];
    }
  }

  static String? _bucket(String? category) {
    final c = (category ?? '').toLowerCase();
    if (c.isEmpty) return null;
    bool has(List<String> keys) => keys.any(c.contains);
    if (has(['food', 'dining', 'restaurant', 'cafe', 'eat', 'drink'])) {
      return 'food';
    }
    if (has(['transport', 'travel', 'fuel', 'cab', 'commute', 'petrol'])) {
      return 'transport';
    }
    if (has(['grocer', 'supermarket'])) return 'groceries';
    if (has(['shop', 'fashion', 'cloth'])) return 'shopping';
    if (has(['bill', 'utilit', 'rent', 'emi', 'recharge'])) return 'bills';
    if (has(['entertain', 'movie', 'subscri', 'fun', 'game'])) {
      return 'entertainment';
    }
    if (has(['health', 'medic', 'pharm', 'doctor', 'fitness'])) return 'health';
    return null;
  }

  Map<String, String> _values(
    NotifContext c,
    String Function(double) money,
    bool hide,
  ) {
    final v = <String, String>{};
    final m = c.merchant?.trim() ?? '';
    final cat = c.category?.trim() ?? '';
    if (m.isNotEmpty) v['merchant'] = m;
    if (cat.isNotEmpty) v['category'] = cat;
    if (!hide) {
      if (c.amount > 0) v['amt'] = money(c.amount);
      if (c.remaining != null) v['left'] = money(max(0.0, c.remaining!));
      if (c.spent != null) v['spent'] = money(c.spent!);
      if (c.limit != null) v['limit'] = money(c.limit!);
      if (c.spent != null && c.limit != null && c.spent! > c.limit!) {
        v['over'] = money(c.spent! - c.limit!);
      }
    }
    if (c.thresholdPct != null) v['pct'] = '${c.thresholdPct}';
    if (c.spendCount != null) v['count'] = '${c.spendCount}';
    if (c.streakDays != null) v['streak'] = '${c.streakDays}';
    return v;
  }

  bool _usable(String template, Map<String, String> values) {
    for (final m in _token.allMatches(template)) {
      if (!values.containsKey(m.group(1))) return false;
    }
    return true;
  }

  String _render(String template, Map<String, String> values) {
    return template
        .replaceAllMapped(_token, (m) => values[m.group(1)] ?? '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
  }

  String _fallback(NotifEvent e) {
    switch (e) {
      case NotifEvent.spend:
        return 'Expense logged.';
      case NotifEvent.income:
        return 'Income recorded.';
      case NotifEvent.budgetAlert:
        return 'Daily budget alert.';
      case NotifEvent.overBudget:
        return 'Daily budget exceeded.';
      case NotifEvent.dailyReminder:
        return 'Time for your daily check-in.';
      case NotifEvent.zeroSpend:
        return 'Zero spends today.';
      case NotifEvent.streak:
        return 'Logging streak continues.';
    }
  }

  // -------------------------------------------------------------------------
  //  THE BANK
  // -------------------------------------------------------------------------

  static const Map<NotificationTone, Map<String, List<String>>> _bank = {
    // ======================================================================
    NotificationTone.playful: {
      'spend.generic': [
        "Caught that {merchant} spend 🕵️ {amt} gone to {category}.",
        "{merchant} just got {amt} richer. Filed under {category}.",
        "Ka-ching! {amt} at {merchant}. Noted, zero judgment 😌",
        "Your wallet felt that one: {amt} at {merchant}.",
        "Plot twist: {merchant} again. {amt} logged.",
        "Spotted! {merchant}, {amt}. I've filed it under {category}.",
        "Money moved to {merchant}. I wrote it down so you don't have to 📒",
        "{merchant} says thanks for the visit 🛎️",
        "Ding! New spend alert: {merchant}.",
        "Another one for the books: {merchant} → {category} 📚",
        "{amt} out the door at {merchant}. {left} still in the tank.",
        "Logged {merchant} before it could escape 🏃",
        "Receipt secured 🧾 {merchant}, {amt}.",
        "I saw that. {merchant}, {amt}. Moving on 😎",
        "Spend #{count} of the day: {merchant}. Busy bee 🐝",
        "Something just left your account, and I caught it 🎣",
      ],
      'spend.food': [
        "Tummy happy, wallet slightly less so 🍕 {amt} at {merchant}.",
        "{merchant} delivered. Spoiler: it was delicious (probably). {amt}.",
        "Snack attack logged! 🍟 {merchant}.",
        "Food fund: -{amt}. Joy level: high 🤤",
        "Calories in, coins out. {merchant} logged 🍜",
        "Your taste buds sent a bill: {amt} at {merchant} 🍔",
      ],
      'spend.transport': [
        "Wheels were turning 🚗 {amt} on {merchant}.",
        "Getting from A to B cost {amt}. Logged under {category}.",
        "Beep beep! {merchant} ride logged 🛺",
        "Journey tracked: {merchant}. Hope the traffic was kind 🚦",
        "Fuel for the journey: {amt} at {merchant} ⛽",
      ],
      'spend.shopping': [
        "Retail therapy logged 🛍️ {amt} at {merchant}.",
        "Cart checked out: {merchant}, {amt}. No take-backs!",
        "New thing alert! 🎁 {merchant} logged.",
        "The cart called, you answered. {amt} at {merchant}.",
        "Treat-yourself mode: ON. {merchant} logged ✨",
      ],
      'spend.bills': [
        "Adulting in progress 🧾 {amt} to {merchant}.",
        "Bill paid, peace restored. {merchant} logged 🕊️",
        "{merchant} got its due: {amt}. Responsible you!",
        "Another bill bites the dust 💥 {merchant}.",
        "Grown-up points earned: {merchant} paid ⭐",
      ],
      'spend.groceries': [
        "Fridge refill! 🥦 {amt} at {merchant}.",
        "Pantry power-up logged: {merchant} 🥫",
        "Stocking up like a pro. {amt} at {merchant}.",
        "Veggies acquired, wallet lighter 🥕 {merchant}.",
      ],
      'spend.entertainment': [
        "Fun fund -{amt} 🎬 {merchant}. Worth it, hopefully!",
        "Vibes purchased at {merchant}. Logged! 🍿",
        "Entertainment budget: engaged. {amt} at {merchant} 🎮",
        "Good times cost {amt}. {merchant} logged 🎉",
      ],
      'spend.health': [
        "Health first 💪 {amt} at {merchant}.",
        "Self-care logged: {merchant}. Good move 🧘",
        "Taking care of you: {amt}, {merchant} 💚",
        "Future you says thanks for this one 🩺 {merchant}.",
      ],
      'spend.big': [
        "Whoa, big one! 😮 {amt} at {merchant}.",
        "That's a chunky spend: {amt} at {merchant}. Logged and watching 👀",
        "Heavy hitter detected 🏋️ {merchant}.",
        "{amt} at {merchant}: the budget just raised an eyebrow 🤨",
        "Big-ticket alert! {merchant} logged 🚨",
      ],
      'spend.small': [
        "Tiny spend, tiny sigh. {amt} at {merchant} ☕",
        "Small but sneaky: {merchant}, {amt}. They add up 🐜",
        "Pocket change moment: {merchant} logged.",
        "Little treat, logged! {merchant} 🍬",
      ],
      'spend.late': [
        "Late-night spending? {merchant}, {amt}. I won't tell 🤫",
        "The night owl strikes again 🦉 {merchant} logged.",
        "Midnight money moves: {amt} at {merchant} 🌙",
        "Sleep is cheaper, just saying 😴 {merchant} logged.",
      ],
      'income': [
        "Cha-ching! 🎉 {amt} just landed.",
        "Money in! {amt} credited. Time to feel rich 💸",
        "Incoming! 🪙 A fresh credit has arrived.",
        "Your balance did a happy dance 💃 +{amt}",
        "Credit alert! {merchant} sent {amt}.",
      ],
      'budget': [
        "Heads up! You've used {pct}% of today's budget 🚦",
        "{pct}% down, {left} left. Pace yourself, champ.",
        "Budget meter is blinking ⚠️ {pct}% used.",
        "Easy there, big spender 😅 {pct}% of the day's budget is gone.",
        "The budget is giving side-eye 👀 ({pct}% used).",
        "{left} left for today. Make it count!",
        "Careful, you're at {pct}%. The day isn't over yet!",
        "Yellow light 🚥 {pct}% spent. Steer wisely.",
      ],
      'over': [
        "Budget broken 🚨 You're over by {over} today.",
        "Oops, over today's limit by {over}. Tomorrow's a fresh start 🌅",
        "The budget has left the chat 💨 ({over} over).",
        "Over the line! Let's tighten up tomorrow 💪",
        "Red alert 🔴 Today's limit is behind you.",
        "Overspent today. It happens! Reset tomorrow 🌱",
      ],
      'remindOk': [
        "Day's wrapping up! You've got {left} left in the tank 🌙",
        "Evening check-in: you're under budget. Nice work 👏",
        "Budget buddy here 🤝 {spent} spent, {left} to spare.",
        "Quick wrap-up time! Anything unlogged? 📝",
        "You're crushing today's budget 💚 Tap to see the recap.",
        "Closing time: {left} saved today. Not bad at all!",
      ],
      'remindOver': [
        "Evening check-in: today ran a bit hot 🔥 Let's reset tomorrow.",
        "Over by {over} today. Tomorrow we reset! 💪",
        "Time for a quick recap. Today was spendy 📋",
        "Day's done, budget's toasted 🍞 Tap for the recap.",
        "Plot twist: you went over. We'll fix it tomorrow 🌅",
      ],
      'zero': [
        "Zero-spend day! 🏆 Your wallet is doing a victory lap.",
        "No spends today. Absolute legend 🙌",
        "Zero. Zilch. Nada. 🎯 Perfect day!",
        "Wallet's resting today 😴✨ Zero spends logged.",
        "You didn't spend today. Treat yourself... to saving more 🌟",
      ],
      'streak': [
        "{streak}-day streak! 🔥 You're on fire.",
        "{streak} days of tracking in a row 📈 Keep it up!",
        "Streak unlocked: {streak} days! 🏅",
        "Day {streak} of being awesome with money 💎",
      ],
    },

    // ======================================================================
    NotificationTone.friendly: {
      'spend.generic': [
        "Logged {amt} at {merchant} under {category}.",
        "Got it: {amt} at {merchant}, saved under {category}.",
        "Added {amt} for {merchant}. You've got {left} left today.",
        "Noted! {merchant} · {amt}.",
        "Your {merchant} payment is in your records now ✅",
        "All set. I've recorded your {merchant} spend.",
        "{amt} at {merchant} is tracked. Nice and tidy 🙂",
        "Saved your {merchant} payment under {category} 📌",
        "Recorded: {merchant}, {amt}. You're doing great today!",
        "Done! {merchant} is logged so you don't have to remember.",
        "Spend #{count} today: {amt} at {merchant}.",
        "Quick update: {amt} to {merchant} has been logged.",
        "Tracked it for you 💛 {merchant}, {amt}.",
        "A new payment was saved to your log 📒",
      ],
      'spend.food': [
        "Enjoy your meal! 🍽️ Logged {amt} at {merchant}.",
        "Hope that was tasty. {merchant} is logged.",
        "Food spend noted: {amt} at {merchant}. Bon appétit!",
        "Something yummy from {merchant}? Logged {amt} 😊",
      ],
      'spend.transport': [
        "Safe travels! 🚗 Logged {amt} for {merchant}.",
        "Ride recorded: {merchant}. Hope the trip was smooth.",
        "Travel expense added: {amt} on {merchant}.",
        "Journey saved. {amt} for {merchant} 🛣️",
      ],
      'spend.shopping': [
        "Hope you love it! 🛍️ Logged {amt} at {merchant}.",
        "Your {merchant} purchase is saved.",
        "Shopping noted: {amt} at {merchant}. Enjoy! 😊",
        "Something new from {merchant}? It's tracked 🎁",
      ],
      'spend.bills': [
        "Bill paid, one less thing to worry about ✅ {merchant}, {amt}.",
        "Your {merchant} bill is recorded. Well done staying on top of it!",
        "Logged {amt} for {merchant}. Responsible move!",
        "{merchant} is taken care of 💛",
      ],
      'spend.groceries': [
        "Groceries recorded: {amt} at {merchant} 🥕",
        "Stocked up! {merchant} is logged.",
        "Added your grocery run: {amt} at {merchant}.",
        "Fresh supplies tracked 🥬 {merchant}.",
      ],
      'spend.entertainment': [
        "Have fun! 🎉 Logged {amt} at {merchant}.",
        "Enjoyment tracked: {merchant} is saved.",
        "Fun spend noted: {amt} for {merchant}. You deserve it 😊",
        "Hope it's a good one 🍿 {merchant} logged.",
      ],
      'spend.health': [
        "Taking care of yourself: logged {amt} at {merchant} 💚",
        "Health expense saved: {merchant}. Glad you're looking after you.",
        "Recorded {amt} for {merchant}. Wishing you well!",
        "Your wellbeing matters 🌿 {merchant} is logged.",
      ],
      'spend.big': [
        "That was a larger spend: {amt} at {merchant}. Logged. You've got {left} left today.",
        "Noted a bigger payment at {merchant}. Just a gentle heads-up 💛",
        "Big one recorded: {amt}. We'll watch the rest of your day together.",
        "A bigger spend at {merchant} is saved. All tracked.",
      ],
      'spend.small': [
        "Small spend, logged: {amt} at {merchant} ☕",
        "Every little bit counts. {merchant} is recorded.",
        "Quick one: {amt} at {merchant}. All tracked!",
        "A little treat from {merchant}? Saved 🙂",
      ],
      'spend.late': [
        "Logged your late-night {merchant} payment 🌙",
        "{amt} at {merchant} is recorded. Rest well tonight!",
        "Night-time spend noted at {merchant}. Sleep well 💤",
        "Saved for you. Now get some rest 🌙 {merchant}.",
      ],
      'income': [
        "Money in! {amt} has been credited 🎉",
        "A credit of {amt} just arrived. Nice!",
        "New income recorded. Wonderful news 💚",
        "{merchant} sent you {amt}. Logged!",
      ],
      'budget': [
        "Gentle nudge: you've used {pct}% of today's budget.",
        "You're at {pct}% for today, with {left} left. You've got this!",
        "Just a heads-up: {pct}% of your daily budget is spent 💛",
        "Check-in: {pct}% used, {left} to go.",
        "A friendly reminder that you've reached {pct}% of today's budget.",
      ],
      'over': [
        "You've gone over today's budget by {over}. No worries, tomorrow's a fresh start 🌱",
        "Today's budget is exceeded by {over}. We'll balance it out together.",
        "It happens! You're over today's limit. Let's plan a lighter tomorrow 💛",
        "Budget passed for today. Be kind to yourself and reset tomorrow.",
        "Over today's limit. A small step: skip one non-essential tomorrow?",
      ],
      'remindOk': [
        "How was your day? You've got {left} left. Great job staying on track 🌟",
        "Evening check-in: you're under budget today. Proud of you! 💚",
        "Time for a quick recap: {spent} spent, {left} saved.",
        "Anything left to log before the day ends? 📝",
        "Wrapping up nicely today. Tap to see your summary 😊",
      ],
      'remindOver': [
        "Evening check-in: today went over by {over}. That's okay, tomorrow's new!",
        "Let's take a quick look at today together 💛",
        "A bit over today, but you're tracking and that's what counts 🌱",
        "Quick recap time. No pressure, just awareness 🤍",
      ],
      'zero': [
        "No spending today. Wonderful job! 🌟",
        "A zero-spend day! Your future self says thank you 💚",
        "You kept your wallet closed today. Proud of you 🙌",
        "Zero spends logged today. That's a win!",
        "Beautiful discipline today 🌿 No spends recorded.",
      ],
      'streak': [
        "{streak} days in a row of tracking. That's fantastic! 🌟",
        "You've logged {streak} days straight. Keep going!",
        "Streak of {streak} days! Consistency is your superpower 💪",
        "Day {streak} of mindful spending 💚",
      ],
    },

    // ======================================================================
    NotificationTone.direct: {
      'spend.generic': [
        "{amt} · {merchant} ({category})",
        "{merchant} · {amt}",
        "−{amt} · {merchant} · {left} left today",
        "{category}: {amt} at {merchant}",
        "Logged: {merchant}, {amt}.",
        "Spent {amt} at {merchant}.",
        "Spend #{count} today · {amt}",
        "{merchant} · {amt} · {spent} spent today",
        "New transaction: {merchant}.",
        "Expense recorded: {category}.",
        "{merchant} payment logged.",
        "Today: {spent} of {limit}.",
      ],
      'spend.food': [
        "Food · {amt} · {merchant}",
        "Food: {merchant} logged.",
      ],
      'spend.transport': [
        "Transport · {amt} · {merchant}",
        "Transport: {merchant} logged.",
      ],
      'spend.shopping': [
        "Shopping · {amt} · {merchant}",
        "Shopping: {merchant} logged.",
      ],
      'spend.bills': [
        "Bill · {amt} · {merchant}",
        "Bill paid: {merchant}.",
      ],
      'spend.groceries': [
        "Groceries · {amt} · {merchant}",
        "Groceries: {merchant} logged.",
      ],
      'spend.entertainment': [
        "Entertainment · {amt} · {merchant}",
        "Entertainment: {merchant} logged.",
      ],
      'spend.health': [
        "Health · {amt} · {merchant}",
        "Health: {merchant} logged.",
      ],
      'spend.big': [
        "Large spend: {amt} · {merchant}.",
        "{amt} at {merchant}. {left} left today.",
        "Large transaction logged.",
        "Big spend noted: {merchant}.",
      ],
      'spend.small': [
        "Small spend: {amt} · {merchant}.",
        "{merchant} · {amt}.",
        "Minor expense logged.",
      ],
      'spend.late': [
        "Late-night spend: {amt} · {merchant}.",
        "Logged after hours: {merchant}.",
        "After-hours transaction recorded.",
      ],
      'income': [
        "+{amt} credited.",
        "Credit: {amt} · {merchant}.",
        "Income recorded.",
        "Credit received.",
      ],
      'budget': [
        "{pct}% of daily budget used.",
        "{pct}% used · {left} left.",
        "Daily budget at {pct}%.",
        "Budget alert: {pct}%.",
      ],
      'over': [
        "Over budget by {over}.",
        "Daily limit exceeded: {spent} of {limit}.",
        "Over today's limit.",
        "Budget exceeded.",
      ],
      'remindOk': [
        "Daily recap: {spent} spent, {left} left.",
        "Under budget today. Review your log.",
        "Unlogged spends? Check before midnight.",
        "{left} remaining today.",
      ],
      'remindOver': [
        "Daily recap: over by {over}.",
        "Over budget today. Review your log.",
        "Daily limit exceeded. Tap for details.",
      ],
      'zero': [
        "Zero spends today.",
        "No expenses logged today.",
        "Zero-spend day recorded.",
        "0 spends · day complete.",
      ],
      'streak': [
        "{streak}-day logging streak.",
        "Streak: {streak} days.",
        "Logged {streak} days in a row.",
        "{streak} consecutive days tracked.",
      ],
    },
  };
}

class _Entry {
  const _Entry(this.id, this.text);
  final String id;
  final String text;
}