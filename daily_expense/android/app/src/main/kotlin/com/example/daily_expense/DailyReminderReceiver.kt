package com.example.daily_expense

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class DailyReminderReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return
        val appCtx = context.applicationContext

        when (intent.action) {
            ACTION_DAILY_REMINDER -> {
                ExpenseNotificationHelper.onDailyReminderAlarm(appCtx)
            }
            Intent.ACTION_BOOT_COMPLETED -> {
                ExpenseNotificationHelper.scheduleDailyReminder(appCtx)
            }
        }
    }

    companion object {
        const val ACTION_DAILY_REMINDER = "com.example.daily_expense.ACTION_DAILY_REMINDER"
    }
}
