package com.example.daily_expense

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

object ExpenseNotificationHelper {

    private const val PREFS_NAME = "expense_notif_prefs"

    // User notification settings keys
    private const val KEY_TONE = "tone" // playful | friendly | direct
    private const val KEY_AUTO_CAPTURE_ENABLED = "auto_capture_enabled"
    private const val KEY_BUDGET_ALERTS_ENABLED = "budget_alerts_enabled"
    private const val KEY_ALERT_THRESHOLD = "alert_threshold"
    private const val KEY_DAILY_REMINDER_ENABLED = "daily_reminder_enabled"
    private const val KEY_REMINDER_MINUTES = "reminder_minutes"
    private const val KEY_MILESTONE_ENABLED = "milestone_enabled"
    private const val KEY_HIDE_AMOUNTS = "hide_amounts"
    private const val KEY_QUIET_ENABLED = "quiet_enabled"
    private const val KEY_QUIET_START = "quiet_start_minutes" // default 22*60 = 1320 (10 PM)
    private const val KEY_QUIET_END = "quiet_end_minutes"     // default 8*60 = 480 (8 AM)

    // Budget & formatting state keys
    private const val KEY_CURRENCY = "currency"
    private const val KEY_INDIAN_GROUPING = "indian_grouping"
    private const val KEY_DAILY_LIMIT = "daily_limit"

    // Daily progress & milestone / Year-in-Review counters
    private const val KEY_TODAY_DATE = "today_date"
    private const val KEY_TODAY_SPENT = "today_spent"
    private const val KEY_TODAY_COUNT = "today_count"
    private const val KEY_THRESHOLD_ALERT_DATE = "threshold_alert_date"
    private const val KEY_LAST_CHECKIN_DATE = "last_checkin_date"

    private const val KEY_TOTAL_CAPTURED = "yir_total_captured"
    private const val KEY_ZERO_SPEND_DAYS = "yir_zero_spend_days"
    private const val KEY_UNDER_BUDGET_DAYS = "yir_under_budget_days"
    private const val KEY_CURRENT_STREAK = "yir_current_streak"
    private const val KEY_BEST_STREAK = "yir_best_streak"

    // Notification channels
    private const val CH_AUTO_CAPTURE = "expense_auto_capture"
    private const val CH_BUDGET_ALERTS = "expense_budget_alerts"
    private const val CH_DAILY_REMINDER = "expense_daily_reminder"
    private const val CH_MILESTONES = "expense_milestones"

    private const val ALARM_REQUEST_CODE = 7701

    private val lock = Any()

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val channels = listOf(
            NotificationChannel(
                CH_AUTO_CAPTURE,
                "Expense Auto-Capture",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Friendly alerts when UPI or bank expenses are logged automatically."
            },
            NotificationChannel(
                CH_BUDGET_ALERTS,
                "Budget Threshold Alerts",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Heads-up warnings when you cross your chosen daily budget percentage."
            },
            NotificationChannel(
                CH_DAILY_REMINDER,
                "Daily Check-In Reminder",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "End-of-day spending summary and streak check-in."
            },
            NotificationChannel(
                CH_MILESTONES,
                "Milestones & Streaks",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Celebrations for zero-spend days, streaks, and tracking milestones."
            },
        )
        channels.forEach { nm.createNotificationChannel(it) }
    }

    fun updateConfig(
        context: Context,
        tone: String,
        autoCaptureEnabled: Boolean,
        budgetAlertsEnabled: Boolean,
        alertThreshold: Int,
        dailyReminderEnabled: Boolean,
        reminderMinutes: Int,
        milestoneEnabled: Boolean,
        hideAmounts: Boolean,
        quietEnabled: Boolean,
        quietStartMinutes: Int,
        quietEndMinutes: Int,
        currency: String,
        indianGrouping: Boolean,
        dailyLimit: Double?,
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val edit = prefs.edit()
            .putString(KEY_TONE, tone)
            .putBoolean(KEY_AUTO_CAPTURE_ENABLED, autoCaptureEnabled)
            .putBoolean(KEY_BUDGET_ALERTS_ENABLED, budgetAlertsEnabled)
            .putInt(KEY_ALERT_THRESHOLD, alertThreshold.coerceIn(50, 100))
            .putBoolean(KEY_DAILY_REMINDER_ENABLED, dailyReminderEnabled)
            .putInt(KEY_REMINDER_MINUTES, reminderMinutes.coerceIn(0, 1439))
            .putBoolean(KEY_MILESTONE_ENABLED, milestoneEnabled)
            .putBoolean(KEY_HIDE_AMOUNTS, hideAmounts)
            .putBoolean(KEY_QUIET_ENABLED, quietEnabled)
            .putInt(KEY_QUIET_START, quietStartMinutes.coerceIn(0, 1439))
            .putInt(KEY_QUIET_END, quietEndMinutes.coerceIn(0, 1439))
            .putString(KEY_CURRENCY, currency.ifEmpty { "₹" })
            .putBoolean(KEY_INDIAN_GROUPING, indianGrouping)

        if (dailyLimit != null && dailyLimit > 0) {
            edit.putFloat(KEY_DAILY_LIMIT, dailyLimit.toFloat())
        }
        edit.apply()

        if (dailyReminderEnabled) {
            scheduleDailyReminder(context)
        } else {
            cancelDailyReminder(context)
        }
    }

    fun syncDailyProgress(context: Context, todaySpent: Double, todayCount: Int) {
        synchronized(lock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val todayStr = todayDateString()
            prefs.edit()
                .putString(KEY_TODAY_DATE, todayStr)
                .putFloat(KEY_TODAY_SPENT, max(0.0, todaySpent).toFloat())
                .putInt(KEY_TODAY_COUNT, max(0, todayCount))
                .apply()
        }
    }

    fun getYearInReviewStats(context: Context): Map<String, Int> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return mapOf(
            "total_captured" to prefs.getInt(KEY_TOTAL_CAPTURED, 0),
            "zero_spend_days" to prefs.getInt(KEY_ZERO_SPEND_DAYS, 0),
            "under_budget_days" to prefs.getInt(KEY_UNDER_BUDGET_DAYS, 0),
            "current_streak" to prefs.getInt(KEY_CURRENT_STREAK, 0),
            "best_streak" to prefs.getInt(KEY_BEST_STREAK, 0),
        )
    }

    /** Called immediately when a UPI notification or Bank SMS payment is captured. */
    fun onExpenseCaptured(context: Context, payment: ParsedUpiPayment) {
        val todayStr = todayDateString()
        val prevSpent: Double
        val newSpent: Double
        val totalCaptured: Int
        var triggerThresholdAlert = false

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val tone = prefs.getString(KEY_TONE, "friendly") ?: "friendly"
        val autoCaptureOn = prefs.getBoolean(KEY_AUTO_CAPTURE_ENABLED, true)
        val budgetAlertsOn = prefs.getBoolean(KEY_BUDGET_ALERTS_ENABLED, true)
        val thresholdPct = prefs.getInt(KEY_ALERT_THRESHOLD, 80)
        val milestoneOn = prefs.getBoolean(KEY_MILESTONE_ENABLED, true)
        val hideAmounts = prefs.getBoolean(KEY_HIDE_AMOUNTS, true)
        val currency = prefs.getString(KEY_CURRENCY, "₹") ?: "₹"
        val indian = prefs.getBoolean(KEY_INDIAN_GROUPING, true)
        val dailyLimit = prefs.getFloat(KEY_DAILY_LIMIT, -1f).toDouble()

        synchronized(lock) {
            val savedDate = prefs.getString(KEY_TODAY_DATE, "")
            prevSpent = if (savedDate == todayStr) {
                prefs.getFloat(KEY_TODAY_SPENT, 0f).toDouble()
            } else {
                0.0
            }
            val prevCount = if (savedDate == todayStr) {
                prefs.getInt(KEY_TODAY_COUNT, 0)
            } else {
                0
            }

            newSpent = prevSpent + payment.amount
            val newCount = prevCount + 1
            totalCaptured = prefs.getInt(KEY_TOTAL_CAPTURED, 0) + 1

            val alreadyWarnedToday = prefs.getString(KEY_THRESHOLD_ALERT_DATE, "") == todayStr
            if (budgetAlertsOn && dailyLimit > 0 && !alreadyWarnedToday) {
                val pctUsed = ((newSpent / dailyLimit) * 100.0).roundToInt()
                if (pctUsed >= thresholdPct) {
                    triggerThresholdAlert = true
                }
            }

            val edit = prefs.edit()
                .putString(KEY_TODAY_DATE, todayStr)
                .putFloat(KEY_TODAY_SPENT, newSpent.toFloat())
                .putInt(KEY_TODAY_COUNT, newCount)
                .putInt(KEY_TOTAL_CAPTURED, totalCaptured)

            if (triggerThresholdAlert) {
                edit.putString(KEY_THRESHOLD_ALERT_DATE, todayStr)
            }
            edit.apply()
        }

        // Respect quiet hours for alert popups (the transaction itself is already saved).
        if (isInQuietHours(prefs)) return
        if (!canPostNotifications(context)) return

        val category = inferQuickCategory(payment.merchant, payment.payeeVpa)

        // Merge payment + budget threshold into ONE notification so phone doesn't buzz twice.
        if (triggerThresholdAlert && dailyLimit > 0) {
            val pctUsed = ((newSpent / dailyLimit) * 100.0).roundToInt()
            val (title, body) = buildThresholdMessage(
                tone = tone,
                merchant = payment.merchant,
                amount = payment.amount,
                newSpent = newSpent,
                dailyLimit = dailyLimit,
                pctUsed = pctUsed,
                hideAmounts = hideAmounts,
                currency = currency,
                indian = indian,
            )
            postNotification(
                context = context,
                channelId = CH_BUDGET_ALERTS,
                notificationId = (System.currentTimeMillis() % 100_000).toInt() + 2000,
                title = title,
                body = body,
                hideAmounts = hideAmounts,
            )
        } else if (autoCaptureOn) {
            val (title, body) = buildCaptureMessage(
                tone = tone,
                merchant = payment.merchant,
                category = category,
                amount = payment.amount,
                newSpent = newSpent,
                dailyLimit = dailyLimit,
                hideAmounts = hideAmounts,
                currency = currency,
                indian = indian,
            )
            postNotification(
                context = context,
                channelId = CH_AUTO_CAPTURE,
                notificationId = (System.currentTimeMillis() % 100_000).toInt() + 1000,
                title = title,
                body = body,
                hideAmounts = hideAmounts,
            )
        }

        // Celebrate tracking milestones (10th, 25th, 50th, 100th, 250th, 500th spend).
        if (milestoneOn && totalCaptured in setOf(10, 25, 50, 100, 250, 500)) {
            val (mTitle, mBody) = buildCountMilestoneMessage(tone, totalCaptured)
            postNotification(
                context = context,
                channelId = CH_MILESTONES,
                notificationId = 9000 + totalCaptured,
                title = mTitle,
                body = mBody,
                hideAmounts = false,
            )
        }
    }

    /** Triggered by DailyReminderReceiver at the user's chosen check-in time. */
    fun onDailyReminderAlarm(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_DAILY_REMINDER_ENABLED, false)) return

        // Always schedule tomorrow's alarm first.
        scheduleDailyReminder(context)

        val todayStr = todayDateString()
        val tone = prefs.getString(KEY_TONE, "friendly") ?: "friendly"
        val milestoneOn = prefs.getBoolean(KEY_MILESTONE_ENABLED, true)
        val hideAmounts = prefs.getBoolean(KEY_HIDE_AMOUNTS, true)
        val currency = prefs.getString(KEY_CURRENCY, "₹") ?: "₹"
        val indian = prefs.getBoolean(KEY_INDIAN_GROUPING, true)
        val dailyLimit = prefs.getFloat(KEY_DAILY_LIMIT, -1f).toDouble()

        val todaySpent: Double
        val todayCount: Int
        val newStreak: Int
        var shouldUpdateStats = false

        synchronized(lock) {
            val savedDate = prefs.getString(KEY_TODAY_DATE, "")
            todaySpent = if (savedDate == todayStr) {
                prefs.getFloat(KEY_TODAY_SPENT, 0f).toDouble()
            } else {
                0.0
            }
            todayCount = if (savedDate == todayStr) {
                prefs.getInt(KEY_TODAY_COUNT, 0)
            } else {
                0
            }

            if (prefs.getString(KEY_LAST_CHECKIN_DATE, "") != todayStr) {
                shouldUpdateStats = true
                val edit = prefs.edit().putString(KEY_LAST_CHECKIN_DATE, todayStr)
                if (todayCount == 0 && todaySpent <= 0.0) {
                    edit.putInt(KEY_ZERO_SPEND_DAYS, prefs.getInt(KEY_ZERO_SPEND_DAYS, 0) + 1)
                }
                if (dailyLimit > 0 && todaySpent <= dailyLimit) {
                    newStreak = prefs.getInt(KEY_CURRENT_STREAK, 0) + 1
                    val best = max(prefs.getInt(KEY_BEST_STREAK, 0), newStreak)
                    edit.putInt(KEY_UNDER_BUDGET_DAYS, prefs.getInt(KEY_UNDER_BUDGET_DAYS, 0) + 1)
                    edit.putInt(KEY_CURRENT_STREAK, newStreak)
                    edit.putInt(KEY_BEST_STREAK, best)
                } else {
                    newStreak = 0
                    if (dailyLimit > 0) {
                        edit.putInt(KEY_CURRENT_STREAK, 0)
                    }
                }
                edit.apply()
            } else {
                newStreak = prefs.getInt(KEY_CURRENT_STREAK, 0)
            }
        }

        if (isInQuietHours(prefs)) return
        if (!canPostNotifications(context)) return

        val (title, body) = buildDailyCheckInMessage(
            tone = tone,
            todaySpent = todaySpent,
            todayCount = todayCount,
            dailyLimit = dailyLimit,
            hideAmounts = hideAmounts,
            currency = currency,
            indian = indian,
        )

        postNotification(
            context = context,
            channelId = CH_DAILY_REMINDER,
            notificationId = 8801,
            title = title,
            body = body,
            hideAmounts = hideAmounts,
        )

        if (shouldUpdateStats && milestoneOn && newStreak in setOf(3, 7, 14, 30)) {
            val (sTitle, sBody) = buildStreakMilestoneMessage(
                tone = tone,
                streakDays = newStreak,
                dailyLimit = dailyLimit,
                hideAmounts = hideAmounts,
                currency = currency,
                indian = indian,
            )
            postNotification(
                context = context,
                channelId = CH_MILESTONES,
                notificationId = 9500 + newStreak,
                title = sTitle,
                body = sBody,
                hideAmounts = hideAmounts,
            )
        }
    }

    fun sendPreviewNotification(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val tone = prefs.getString(KEY_TONE, "friendly") ?: "friendly"
        val hideAmounts = prefs.getBoolean(KEY_HIDE_AMOUNTS, true)
        val currency = prefs.getString(KEY_CURRENCY, "₹") ?: "₹"
        val indian = prefs.getBoolean(KEY_INDIAN_GROUPING, true)
        val rawLimit = prefs.getFloat(KEY_DAILY_LIMIT, -1f).toDouble()
        val sampleLimit = if (rawLimit > 0) rawLimit else 1226.0

        val (title, body) = buildCaptureMessage(
            tone = tone,
            merchant = "Swiggy",
            category = "Food",
            amount = 240.0,
            newSpent = 520.0,
            dailyLimit = sampleLimit,
            hideAmounts = hideAmounts,
            currency = currency,
            indian = indian,
        )

        postNotification(
            context = context,
            channelId = CH_AUTO_CAPTURE,
            notificationId = 7777,
            title = title,
            body = body,
            hideAmounts = hideAmounts,
        )
    }

    fun scheduleDailyReminder(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_DAILY_REMINDER_ENABLED, false)) return

        val minutes = prefs.getInt(KEY_REMINDER_MINUTES, 21 * 60)
        val hour = minutes / 60
        val minute = minutes % 60

        val now = Calendar.getInstance()
        val target = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            if (!after(now)) {
                add(Calendar.DAY_OF_YEAR, 1)
            }
        }

        val intent = Intent(context, DailyReminderReceiver::class.java).apply {
            action = DailyReminderReceiver.ACTION_DAILY_REMINDER
        }
        val pi = PendingIntent.getBroadcast(
            context,
            ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !am.canScheduleExactAlarms()) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, target.timeInMillis, pi)
            } else {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, target.timeInMillis, pi)
            }
        } catch (_: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, target.timeInMillis, pi)
        }
    }

    fun cancelDailyReminder(context: Context) {
        val intent = Intent(context, DailyReminderReceiver::class.java).apply {
            action = DailyReminderReceiver.ACTION_DAILY_REMINDER
        }
        val pi = PendingIntent.getBroadcast(
            context,
            ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        ) ?: return
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(pi)
        pi.cancel()
    }

    // --------------------------------------------------------- Copy Builders

    private fun buildCaptureMessage(
        tone: String,
        merchant: String,
        category: String,
        amount: Double,
        newSpent: Double,
        dailyLimit: Double,
        hideAmounts: Boolean,
        currency: String,
        indian: Boolean,
    ): Pair<String, String> {
        val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        val isLateNight = hour >= 23 || hour <= 3
        val amtStr = formatMoney(amount, currency, indian)
        val hasBudget = dailyLimit > 0
        val left = max(0.0, dailyLimit - newSpent)
        val budgetPhrase = if (hasBudget) {
            "your ${formatMoney(dailyLimit, currency, indian)} for today"
        } else {
            ""
        }
        val leftStr = formatMoney(left, currency, indian)

        if (hideAmounts) {
            return when (tone) {
                "playful" -> when {
                    category == "Other" ->
                        "Quick check: Who's $merchant? ☕" to
                            "Logged under Other (amount hidden). Was that chai or food? Tap to teach me once."
                    isLateNight && category == "Food" ->
                        "Midnight cravings strike again? 🌙" to
                            "$merchant saved to Food. No judgment—tap to check what's left for today."
                    category == "Gym" || category == "Health" ->
                        "Investing in yourself 💪" to
                            "$merchant logged under $category. Best kind of spend!"
                    else ->
                        "Caught that $merchant spend ✨" to
                            "Saved under $category. Tap to peek at your budget for today 👀"
                }
                "direct" ->
                    "$merchant · $category" to
                        "Expense logged (amount hidden on lock screen). Tap to view details."
                else -> when {
                    category == "Other" ->
                        "New payment to $merchant" to
                            "Saved under Other (amount hidden). Tap to pick a category so I remember next time."
                    else ->
                        "Logged $merchant under $category" to
                            "Amount hidden on lock screen. Tap to check your progress for today."
                }
            }
        }

        // Normal mode (amounts visible)
        return when (tone) {
            "playful" -> when {
                category == "Other" ->
                    "Quick check: Who's $merchant? ☕" to
                        "Logged $amtStr under Other. Was that chai or snacks? Tap to teach me once."
                isLateNight && category == "Food" ->
                    "Midnight cravings strike again? 🌙" to
                        "$amtStr at $merchant saved to Food." +
                        if (hasBudget) " $leftStr left of $budgetPhrase." else " No judgment, just keeping score!"
                category == "Gym" || category == "Health" ->
                    "Investing in yourself 💪" to
                        "$amtStr at $merchant logged under $category. Best kind of expense."
                category == "Food" ->
                    "Caught that $merchant order 🍕" to
                        "$amtStr logged under Food." +
                        if (hasBudget) " $leftStr left of $budgetPhrase." else ""
                else ->
                    "Got it—$amtStr at $merchant ✨" to
                        "Filed under $category." +
                        if (hasBudget) " You still have $leftStr left of $budgetPhrase." else ""
            }
            "direct" ->
                "$amtStr · $merchant ($category)" to
                    if (hasBudget) "$leftStr left of $budgetPhrase." else "Recorded under $category."
            else -> when {
                category == "Other" ->
                    "Paid $amtStr to $merchant" to
                        "Saved under Other. Tap to categorize once and I'll remember it next time."
                else ->
                    "Logged $amtStr at $merchant" to
                        "Added to $category." +
                        if (hasBudget) " You have $leftStr left of $budgetPhrase." else ""
            }
        }
    }

    private fun buildThresholdMessage(
        tone: String,
        merchant: String,
        amount: Double,
        newSpent: Double,
        dailyLimit: Double,
        pctUsed: Int,
        hideAmounts: Boolean,
        currency: String,
        indian: Boolean,
    ): Pair<String, String> {
        val amtStr = formatMoney(amount, currency, indian)
        val spentStr = formatMoney(newSpent, currency, indian)
        val budgetPhrase = "your ${formatMoney(dailyLimit, currency, indian)} for today"
        val left = max(0.0, dailyLimit - newSpent)
        val leftStr = formatMoney(left, currency, indian)

        if (hideAmounts) {
            return when (tone) {
                "playful" ->
                    "Heads up—$pctUsed% of today's budget used 🚦" to
                        "$merchant pushed you past $pctUsed%. Amounts hidden on lock screen—tap to check what's left."
                "direct" ->
                    "$pctUsed% of today's budget used" to
                        "$merchant logged. Tap to view remaining balance."
                else ->
                    "You've used $pctUsed% of today's budget" to
                        "After $merchant, you're at $pctUsed%. Tap to review your remaining amount."
            }
        }

        return when (tone) {
            "playful" ->
                "Heads up—$pctUsed% of $budgetPhrase used 🚦" to
                    "$amtStr at $merchant pushed you to $spentStr. " +
                    if (left > 0) "$leftStr left for tonight!" else "You've hit your full amount for today!"
            "direct" ->
                "$pctUsed% of $budgetPhrase used" to
                    "$amtStr at $merchant · $spentStr spent · $leftStr remaining."
            else ->
                "You've used $pctUsed% of $budgetPhrase" to
                    "Logged $amtStr at $merchant ($spentStr total). " +
                    if (left > 0) "You have $leftStr left today." else "You've reached today's target."
        }
    }

    private fun buildDailyCheckInMessage(
        tone: String,
        todaySpent: Double,
        todayCount: Int,
        dailyLimit: Double,
        hideAmounts: Boolean,
        currency: String,
        indian: Boolean,
    ): Pair<String, String> {
        val hasBudget = dailyLimit > 0
        val budgetPhrase = if (hasBudget) {
            "your ${formatMoney(dailyLimit, currency, indian)} for today"
        } else {
            ""
        }
        val spentStr = formatMoney(todaySpent, currency, indian)
        val saved = max(0.0, dailyLimit - todaySpent)
        val savedStr = formatMoney(saved, currency, indian)

        if (todayCount == 0 && todaySpent <= 0.0) {
            return when (tone) {
                "playful" ->
                    (if (hideAmounts) "Zero spends today! 🏆" else "${currency}0 spent today! 🏆") to
                        "Not a single rupee left your account today. Your Savings Vault just smiled."
                "direct" ->
                    "Daily check-in: 0 spends" to
                        if (hasBudget && !hideAmounts) "Full $budgetPhrase untouched." else "No expenses recorded today."
                else ->
                    "Zero-spend day! ✨" to
                        if (hasBudget && !hideAmounts) {
                            "You kept all of $budgetPhrase intact today. Great discipline!"
                        } else {
                            "No expenses logged today. Keep the momentum going!"
                        }
            }
        }

        if (hideAmounts) {
            return when (tone) {
                "playful" ->
                    "Evening check-in: $todayCount spends today ✨" to
                        "Amounts are tucked away for privacy. Tap for a 5-second review of today."
                "direct" ->
                    "Daily check-in: $todayCount transactions" to
                        "Tap to review today's spending summary."
                else ->
                    "Your daily check-in is ready" to
                        "You logged $todayCount ${if (todayCount == 1) "spend" else "spends"} today. Tap to review."
            }
        }

        val underBudget = hasBudget && todaySpent <= dailyLimit
        return when (tone) {
            "playful" ->
                if (underBudget) {
                    "Smooth day, boss ✨" to
                        "You spent $spentStr and saved $savedStr out of $budgetPhrase. Tap for a 5-sec review."
                } else {
                    "Day wrapped: $spentStr spent 🧾" to
                        "$todayCount ${if (todayCount == 1) "spend" else "spends"} logged today. Tap to check where it went."
                }
            "direct" ->
                "Daily summary: $spentStr ($todayCount spends)" to
                    if (hasBudget) "Target: $budgetPhrase · Remaining: $savedStr." else "Tap to review today's list."
            else ->
                if (underBudget) {
                    "Nice pacing today! 🎯" to
                        "You spent $spentStr out of $budgetPhrase, leaving $savedStr saved."
                } else {
                    "Today's spending check-in" to
                        "You logged $spentStr across $todayCount ${if (todayCount == 1) "spend" else "spends"} today."
                }
        }
    }

    private fun buildCountMilestoneMessage(tone: String, count: Int): Pair<String, String> {
        return when (tone) {
            "playful" ->
                "$count spends tracked automatically! 🎉" to
                    "Zero manual typing, full clarity. Your future self owes you a coffee."
            "direct" ->
                "Milestone: $count transactions tracked" to
                    "Your spending insights and Year-in-Review stats are building up."
            else ->
                "Milestone unlocked: $count expenses tracked 🌟" to
                    "Thanks for letting Daily Expense keep score for you!"
        }
    }

    private fun buildStreakMilestoneMessage(
        tone: String,
        streakDays: Int,
        dailyLimit: Double,
        hideAmounts: Boolean,
        currency: String,
        indian: Boolean,
    ): Pair<String, String> {
        val budgetNote = if (dailyLimit > 0 && !hideAmounts) {
            "your ${formatMoney(dailyLimit, currency, indian)} for today"
        } else {
            "your daily target"
        }
        return when (tone) {
            "playful" ->
                "$streakDays-day streak under budget! 🔥" to
                    "$streakDays days in a row staying within $budgetNote. Unstoppable!"
            "direct" ->
                "$streakDays-day under-budget streak" to
                    "Stayed within $budgetNote for $streakDays consecutive days."
            else ->
                "You're on a $streakDays-day streak! 🎉" to
                    "You've stayed within $budgetNote for $streakDays days straight."
        }
    }

    // --------------------------------------------------------- Helpers

    private fun postNotification(
        context: Context,
        channelId: String,
        notificationId: Int,
        title: String,
        body: String,
        hideAmounts: Boolean,
    ) {
        ensureChannels(context)

        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = if (launchIntent != null) {
            PendingIntent.getActivity(
                context,
                notificationId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        } else {
            null
        }

        val visibility = if (hideAmounts) {
            NotificationCompat.VISIBILITY_PRIVATE
        } else {
            NotificationCompat.VISIBILITY_PUBLIC
        }

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setVisibility(visibility)
            .setAutoCancel(true)
            .setPriority(
                if (channelId == CH_BUDGET_ALERTS) {
                    NotificationCompat.PRIORITY_HIGH
                } else {
                    NotificationCompat.PRIORITY_DEFAULT
                }
            )

        if (contentPendingIntent != null) {
            builder.setContentIntent(contentPendingIntent)
        }

        try {
            NotificationManagerCompat.from(context).notify(notificationId, builder.build())
        } catch (_: SecurityException) {
            // Permission not granted on Android 13+.
        }
    }

    private fun canPostNotifications(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return false
        }
        return NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    private fun isInQuietHours(prefs: android.content.SharedPreferences): Boolean {
        if (!prefs.getBoolean(KEY_QUIET_ENABLED, true)) return false
        val start = prefs.getInt(KEY_QUIET_START, 22 * 60)
        val end = prefs.getInt(KEY_QUIET_END, 8 * 60)
        if (start == end) return false

        val cal = Calendar.getInstance()
        val nowMins = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        return if (start > end) {
            // Wraps past midnight, e.g. 22:00 (1320) -> 08:00 (480)
            nowMins >= start || nowMins < end
        } else {
            nowMins in start until end
        }
    }

    private fun todayDateString(): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        return fmt.format(Date())
    }

    private fun inferQuickCategory(merchant: String, vpa: String?): String {
        val s = "${merchant.lowercase(Locale.ROOT)} ${(vpa ?: "").lowercase(Locale.ROOT)}"
        return when {
            listOf("zomato", "swiggy", "blinkit", "zepto", "instamart", "cafe", "coffee", "chai", "tea", "bakery", "restaurant", "biryani", "pizza", "burger", "dosa", "idli", "tiffin").any { s.contains(it) } -> "Food"
            listOf("gym", "cult", "fitpass", "fitness", "yoga").any { s.contains(it) } -> "Gym"
            listOf("pharmacy", "medplus", "apollo", "1mg", "clinic", "hospital").any { s.contains(it) } -> "Health"
            listOf("petrol", "diesel", "fuel", "indianoil", "hpcl", "bpcl", "shell").any { s.contains(it) } -> "Fuel"
            listOf("uber", "ola", "rapido", "metro", "irctc", "redbus", "indigo").any { s.contains(it) } -> "Transport"
            listOf("netflix", "spotify", "youtube", "hotstar", "prime").any { s.contains(it) } -> "Subscriptions"
            listOf("airtel", "jio", "electricity", "broadband", "bescom", "tsspdcl").any { s.contains(it) } -> "Bills"
            listOf("amazon", "flipkart", "myntra", "ajio", "dmart", "zudio").any { s.contains(it) } -> "Shopping"
            else -> "Other"
        }
    }

    fun formatMoney(amount: Double, currency: String, indian: Boolean): String {
        val negative = amount < 0
        val absVal = abs(amount)
        val whole = absVal.toLong()
        val paise = ((absVal - whole) * 100.0).roundToInt()

        val formattedWhole = if (indian) {
            formatIndianInteger(whole)
        } else {
            DecimalFormat("#,##0", DecimalFormatSymbols(Locale.US)).format(whole)
        }

        val sign = if (negative) "-" else ""
        return if (paise in 1..99) {
            val pStr = paise.toString().padStart(2, '0')
            "$sign$currency$formattedWhole.$pStr"
        } else {
            "$sign$currency$formattedWhole"
        }
    }

    private fun formatIndianInteger(n: Long): String {
        val s = n.toString()
        if (s.length <= 3) return s
        val last3 = s.takeLast(3)
        var rest = s.dropLast(3)
        val groups = ArrayList<String>()
        while (rest.length > 2) {
            groups.add(0, rest.takeLast(2))
            rest = rest.dropLast(2)
        }
        if (rest.isNotEmpty()) {
            groups.add(0, rest)
        }
        return groups.joinToString(",") + "," + last3
    }
}
