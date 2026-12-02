package com.example.daily_expense

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationManagerCompat
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID

class UpiNotificationListener : NotificationListenerService() {

    override fun onListenerConnected() {
        super.onListenerConnected()
        notifyFlutterOnMainThread()
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
            getTrackingMode(applicationContext) == MODE_NOTIFICATION
        ) {
            try {
                requestRebind(ComponentName(this, UpiNotificationListener::class.java))
            } catch (_: Exception) {
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (getTrackingMode(applicationContext) != MODE_NOTIFICATION) return

        val notification = sbn?.notification ?: return
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString().orEmpty()

        val parsed = UpiNotificationParser.parse(
            packageName = sbn.packageName.orEmpty(),
            title = title,
            text = text,
            bigText = bigText,
            postTimeMillis = sbn.postTime,
        ) ?: return

        if (enqueueIfNotDuplicate(applicationContext, parsed)) {
            if (parsed.txType == "expense") {
                ExpenseNotificationHelper.onExpenseCaptured(applicationContext, parsed)
            }
            notifyFlutterOnMainThread()
        }
    }

    companion object {
        const val MODE_NONE = "none"
        const val MODE_NOTIFICATION = "notification"
        const val MODE_SMS = "sms"

        private const val PREFS_NAME = "upi_listener_store"
        private const val KEY_TRACKING_MODE = "tracking_mode"
        private const val KEY_QUEUE = "pending_queue"
        private const val KEY_RECENT_DEDUP = "recent_dedup"
        private const val DEDUP_WINDOW_MS = 21_600_000L

        private val lock = Any()

        @Volatile
        var activeChannel: MethodChannel? = null

        fun getTrackingMode(context: Context): String {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return prefs.getString(KEY_TRACKING_MODE, MODE_NONE) ?: MODE_NONE
        }

        fun setTrackingMode(context: Context, mode: String) {
            val normalized = when (mode) {
                MODE_NOTIFICATION -> MODE_NOTIFICATION
                MODE_SMS -> MODE_SMS
                else -> MODE_NONE
            }
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putString(KEY_TRACKING_MODE, normalized).apply()
            if (normalized == MODE_NOTIFICATION) {
                ensureRebind(context)
            }
        }

        fun ensureRebind(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
            if (getTrackingMode(context) != MODE_NOTIFICATION) return
            val enabled = NotificationManagerCompat
                .getEnabledListenerPackages(context)
                .contains(context.packageName)
            if (enabled) {
                try {
                    requestRebind(ComponentName(context, UpiNotificationListener::class.java))
                } catch (_: Exception) {
                }
            }
        }

        fun notifyFlutterOnMainThread() {
            val ch = activeChannel ?: return
            Handler(Looper.getMainLooper()).post {
                try {
                    ch.invokeMethod("onPendingUpdated", null)
                } catch (_: Exception) {
                }
            }
        }

        fun toIsoUtc(millis: Long): String {
            val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
            fmt.timeZone = TimeZone.getTimeZone("UTC")
            return fmt.format(Date(millis))
        }

        fun enqueueIfNotDuplicate(context: Context, payment: ParsedUpiPayment): Boolean {
            synchronized(lock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val now = System.currentTimeMillis()

                val recentRaw = prefs.getString(KEY_RECENT_DEDUP, "[]") ?: "[]"
                val recentArr = try { JSONArray(recentRaw) } catch (_: Exception) { JSONArray() }
                val prunedRecent = JSONArray()

                val amountCents = Math.round(payment.amount * 100)

                for (i in 0 until recentArr.length()) {
                    val item = recentArr.optJSONObject(i) ?: continue
                    val ts = item.optLong("ts", 0L)
                    if (now - ts > DEDUP_WINDOW_MS) continue
                    prunedRecent.put(item)

                    val prevUtr = item.optString("utr", "")
                    if (!payment.utrRef.isNullOrBlank() && prevUtr == payment.utrRef) {
                        return false
                    }
                    val prevCents = item.optLong("cents", -1L)
                    val prevType = item.optString("tx_type", "expense")
                    if (prevCents == amountCents && prevType == payment.txType) {
                        return false
                    }
                }

                prunedRecent.put(
                    JSONObject().apply {
                        put("ts", now)
                        put("utr", payment.utrRef ?: "")
                        put("cents", amountCents)
                        put("tx_type", payment.txType)
                    }
                )

                val queueRaw = prefs.getString(KEY_QUEUE, "[]") ?: "[]"
                val queueArr = try { JSONArray(queueRaw) } catch (_: Exception) { JSONArray() }

                queueArr.put(
                    JSONObject().apply {
                        put("qid", UUID.randomUUID().toString())
                        put("amount", payment.amount)
                        put("merchant", payment.merchant)
                        put("payee_vpa", payment.payeeVpa ?: JSONObject.NULL)
                        put("utr_ref", payment.utrRef ?: JSONObject.NULL)
                        put("tx_type", payment.txType)
                        put("payment_mode", payment.paymentMode)
                        put("source", payment.source)
                        put("raw_note", "[${payment.sourceApp}] ${payment.rawNote}")
                        put("occurred_at", toIsoUtc(payment.occurredAtMillis))
                    }
                )

                prefs.edit()
                    .putString(KEY_RECENT_DEDUP, prunedRecent.toString())
                    .putString(KEY_QUEUE, queueArr.toString())
                    .apply()

                return true
            }
        }

        /**
         * Returns queued offline items WITHOUT deleting them yet.
         * Items are only removed once Flutter confirms they were saved to the server.
         */
        fun consumePending(context: Context): List<Any> {
            synchronized(lock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val queueRaw = prefs.getString(KEY_QUEUE, "[]") ?: "[]"
                val queueArr = try { JSONArray(queueRaw) } catch (_: Exception) { JSONArray() }
                if (queueArr.length() == 0) return emptyList()

                var mutated = false
                val result = ArrayList<Any>(queueArr.length())
                for (i in 0 until queueArr.length()) {
                    val obj = queueArr.optJSONObject(i) ?: continue
                    var qid = obj.optString("qid", "")
                    if (qid.isEmpty()) {
                        qid = UUID.randomUUID().toString()
                        obj.put("qid", qid)
                        mutated = true
                    }
                    val item = HashMap<String, Any?>()
                    item["qid"] = qid
                    item["amount"] = obj.optDouble("amount")
                    item["merchant"] = obj.optString("merchant")
                    item["payee_vpa"] = if (obj.isNull("payee_vpa")) null else obj.optString("payee_vpa")
                    item["utr_ref"] = if (obj.isNull("utr_ref")) null else obj.optString("utr_ref")
                    item["tx_type"] = obj.optString("tx_type", "expense")
                    item["payment_mode"] = obj.optString("payment_mode", "upi")
                    item["source"] = obj.optString("source", "upi_notification")
                    item["raw_note"] = if (obj.isNull("raw_note")) null else obj.optString("raw_note")
                    item["occurred_at"] = obj.optString("occurred_at")
                    result.add(item)
                }

                if (mutated) {
                    prefs.edit().putString(KEY_QUEUE, queueArr.toString()).apply()
                }
                return result
            }
        }

        fun ackPending(context: Context, ackIds: List<String>) {
            if (ackIds.isEmpty()) return
            synchronized(lock) {
                val ackSet = ackIds.toHashSet()
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val queueRaw = prefs.getString(KEY_QUEUE, "[]") ?: "[]"
                val queueArr = try { JSONArray(queueRaw) } catch (_: Exception) { JSONArray() }
                val remaining = JSONArray()
                for (i in 0 until queueArr.length()) {
                    val obj = queueArr.optJSONObject(i) ?: continue
                    val qid = obj.optString("qid", "")
                    if (qid.isNotEmpty() && qid in ackSet) continue
                    remaining.put(obj)
                }
                prefs.edit().putString(KEY_QUEUE, remaining.toString()).apply()
            }
        }
    }
}
