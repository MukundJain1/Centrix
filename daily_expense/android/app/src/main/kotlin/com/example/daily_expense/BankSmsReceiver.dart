package com.example.daily_expense

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

class BankSmsReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        // Only run if the user explicitly chose Bank SMS mode.
        if (UpiNotificationListener.getTrackingMode(context) != UpiNotificationListener.MODE_SMS) {
            return
        }

        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (messages.isEmpty()) return

        val groupedBodies = LinkedHashMap<String, StringBuilder>()
        var latestTimestamp = System.currentTimeMillis()

        for (sms in messages) {
            val sender = sms.originatingAddress.orEmpty()
            val body = sms.messageBody.orEmpty()
            if (sms.timestampMillis > 0) {
                latestTimestamp = sms.timestampMillis
            }
            groupedBodies.getOrPut(sender) { StringBuilder() }.append(body)
        }

        for ((sender, bodyBuilder) in groupedBodies) {
            val parsed = UpiNotificationParser.parseSms(
                sender = sender,
                body = bodyBuilder.toString(),
                timestampMillis = latestTimestamp,
            ) ?: continue

            if (UpiNotificationListener.enqueueIfNotDuplicate(context.applicationContext, parsed)) {
                UpiNotificationListener.notifyFlutterOnMainThread()
            }
        }
    }
}