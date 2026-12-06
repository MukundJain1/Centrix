package com.example.daily_expense

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.provider.Telephony
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.example.daily_expense/upi_listener"
    private val liveSmsPermCode = 4102
    private val notifPermCode = 4103
    private val readSmsInboxPermCode = 4104

    private val smsExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var pendingLiveSmsResult: MethodChannel.Result? = null
    private var pendingReadSmsResult: MethodChannel.Result? = null
    private var pendingNotifResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ExpenseNotificationHelper.ensureChannels(applicationContext)
        UpiNotificationListener.ensureRebind(applicationContext)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        UpiNotificationListener.activeChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getTrackingMode" -> {
                    result.success(UpiNotificationListener.getTrackingMode(applicationContext))
                }

                "setTrackingMode" -> {
                    val mode = call.argument<String>("mode") ?: UpiNotificationListener.MODE_NONE
                    UpiNotificationListener.setTrackingMode(applicationContext, mode)
                    result.success(true)
                }

                "isPermissionGranted" -> {
                    val enabled = NotificationManagerCompat
                        .getEnabledListenerPackages(this)
                        .contains(packageName)
                    if (enabled) {
                        UpiNotificationListener.ensureRebind(applicationContext)
                    }
                    result.success(enabled)
                }

                "openNotificationSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(true)
                    } catch (_: ActivityNotFoundException) {
                        openAppDetailsSettings(result)
                    } catch (e: Exception) {
                        result.error("SETTINGS_ERROR", e.message, null)
                    }
                }

                "isSmsPermissionGranted" -> {
                    val receiveOk = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECEIVE_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    result.success(receiveOk)
                }

                "requestSmsPermission" -> {
                    val receiveOk = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECEIVE_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    if (receiveOk) {
                        result.success("granted")
                        return@setMethodCallHandler
                    }
                    if (pendingLiveSmsResult != null) {
                        result.error("IN_PROGRESS", "Permission request already running.", null)
                        return@setMethodCallHandler
                    }
                    pendingLiveSmsResult = result
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(Manifest.permission.RECEIVE_SMS),
                        liveSmsPermCode
                    )
                }

                "isReadSmsPermissionGranted" -> {
                    val readOk = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.READ_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    result.success(readOk)
                }

                "requestReadSmsPermission" -> {
                    val readOk = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.READ_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    if (readOk) {
                        result.success("granted")
                        return@setMethodCallHandler
                    }
                    if (pendingReadSmsResult != null) {
                        result.error("IN_PROGRESS", "Permission request already running.", null)
                        return@setMethodCallHandler
                    }
                    pendingReadSmsResult = result
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(Manifest.permission.READ_SMS),
                        readSmsInboxPermCode
                    )
                }

                "scanPastSmsInbox" -> {
                    val days = call.argument<Int>("days") ?: 30
                    val readOk = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.READ_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    if (!readOk) {
                        result.error("SMS_PERMISSION_DENIED", "READ_SMS permission not granted.", null)
                        return@setMethodCallHandler
                    }
                    smsExecutor.execute {
                        try {
                            val items = scanBankSmsInbox(days)
                            mainHandler.post { result.success(items) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("SMS_SCAN_FAILED", e.message, null) }
                        }
                    }
                }

                "isPostNotificationGranted" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
                    } else {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS
                        ) == PackageManager.PERMISSION_GRANTED
                        result.success(granted)
                    }
                }

                "requestPostNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    val already = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.POST_NOTIFICATIONS
                    ) == PackageManager.PERMISSION_GRANTED
                    if (already) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    if (pendingNotifResult != null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    pendingNotifResult = result
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                        notifPermCode
                    )
                }

                "syncNotificationConfig" -> {
                    val limitArg = call.argument<Number>("daily_limit")?.toDouble()
                    ExpenseNotificationHelper.updateConfig(
                        context = applicationContext,
                        tone = call.argument<String>("tone") ?: "friendly",
                        autoCaptureEnabled = call.argument<Boolean>("auto_capture_enabled") ?: true,
                        budgetAlertsEnabled = call.argument<Boolean>("budget_alerts_enabled") ?: true,
                        alertThreshold = call.argument<Int>("alert_threshold") ?: 80,
                        dailyReminderEnabled = call.argument<Boolean>("daily_reminder_enabled") ?: false,
                        reminderMinutes = call.argument<Int>("reminder_minutes") ?: (21 * 60),
                        milestoneEnabled = call.argument<Boolean>("milestone_enabled") ?: true,
                        hideAmounts = call.argument<Boolean>("hide_amounts") ?: true,
                        quietEnabled = call.argument<Boolean>("quiet_enabled") ?: true,
                        quietStartMinutes = call.argument<Int>("quiet_start_minutes") ?: (22 * 60),
                        quietEndMinutes = call.argument<Int>("quiet_end_minutes") ?: (8 * 60),
                        currency = call.argument<String>("currency") ?: "₹",
                        indianGrouping = call.argument<Boolean>("indian_grouping") ?: true,
                        dailyLimit = limitArg,
                    )
                    result.success(true)
                }

                "syncDailyProgress" -> {
                    val spent = call.argument<Number>("today_spent")?.toDouble() ?: 0.0
                    val count = call.argument<Int>("today_count") ?: 0
                    ExpenseNotificationHelper.syncDailyProgress(applicationContext, spent, count)
                    result.success(true)
                }

                "sendPreviewNotification" -> {
                    ExpenseNotificationHelper.sendPreviewNotification(applicationContext)
                    result.success(true)
                }

                "getYearInReviewStats" -> {
                    result.success(ExpenseNotificationHelper.getYearInReviewStats(applicationContext))
                }

                "openAppSettings" -> {
                    openAppDetailsSettings(result)
                }

                "consumePending" -> {
                    UpiNotificationListener.ensureRebind(applicationContext)
                    val items = UpiNotificationListener.consumePending(applicationContext)
                    result.success(items)
                }

                "ackPending" -> {
                    val ids = call.argument<List<String>>("qids") ?: emptyList()
                    UpiNotificationListener.ackPending(applicationContext, ids)
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun scanBankSmsInbox(days: Int): List<Map<String, Any?>> {
        val safeDays = days.coerceIn(1, 365)
        val cutoffMillis = System.currentTimeMillis() - (safeDays * 86_400_000L)
        val results = ArrayList<Map<String, Any?>>()
        val seenUtrs = HashSet<String>()

        val cursor = contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(
                Telephony.Sms.ADDRESS,
                Telephony.Sms.BODY,
                Telephony.Sms.DATE
            ),
            "${Telephony.Sms.DATE} >= ?",
            arrayOf(cutoffMillis.toString()),
            "${Telephony.Sms.DATE} DESC"
        ) ?: return results

        cursor.use { c ->
            val idxAddress = c.getColumnIndex(Telephony.Sms.ADDRESS)
            val idxBody = c.getColumnIndex(Telephony.Sms.BODY)
            val idxDate = c.getColumnIndex(Telephony.Sms.DATE)

            while (c.moveToNext()) {
                val sender = if (idxAddress >= 0) c.getString(idxAddress).orEmpty() else ""
                val body = if (idxBody >= 0) c.getString(idxBody).orEmpty() else ""
                val ts = if (idxDate >= 0) c.getLong(idxDate) else 0L

                val parsed = UpiNotificationParser.parseSms(
                    sender = sender,
                    body = body,
                    timestampMillis = ts
                ) ?: continue

                if (!parsed.utrRef.isNullOrBlank() && !seenUtrs.add(parsed.utrRef)) {
                    continue
                }

                val map = HashMap<String, Any?>()
                map["amount"] = parsed.amount
                map["merchant"] = parsed.merchant
                map["payee_vpa"] = parsed.payeeVpa
                map["utr_ref"] = parsed.utrRef
                map["tx_type"] = parsed.txType
                map["payment_mode"] = parsed.paymentMode
                map["source"] = "sms"
                map["raw_note"] = "[${parsed.sourceApp}] ${parsed.rawNote}"
                map["occurred_at"] = UpiNotificationListener.toIsoUtc(parsed.occurredAtMillis)
                results.add(map)
            }
        }
        return results
    }

    private fun openAppDetailsSettings(result: MethodChannel.Result) {
        try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", packageName, null)
            }
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.error("SETTINGS_UNAVAILABLE", e.message, null)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            liveSmsPermCode -> {
                val callback = pendingLiveSmsResult
                pendingLiveSmsResult = null
                if (callback != null) {
                    val granted = grantResults.isNotEmpty() &&
                        grantResults[0] == PackageManager.PERMISSION_GRANTED
                    if (granted) {
                        callback.success("granted")
                    } else {
                        val canAskAgain = ActivityCompat.shouldShowRequestPermissionRationale(
                            this,
                            Manifest.permission.RECEIVE_SMS
                        )
                        callback.success(if (canAskAgain) "denied" else "permanently_denied")
                    }
                }
            }
            readSmsInboxPermCode -> {
                val callback = pendingReadSmsResult
                pendingReadSmsResult = null
                if (callback != null) {
                    val granted = grantResults.isNotEmpty() &&
                        grantResults[0] == PackageManager.PERMISSION_GRANTED
                    if (granted) {
                        callback.success("granted")
                    } else {
                        val canAskAgain = ActivityCompat.shouldShowRequestPermissionRationale(
                            this,
                            Manifest.permission.READ_SMS
                        )
                        callback.success(if (canAskAgain) "denied" else "permanently_denied")
                    }
                }
            }
            notifPermCode -> {
                val callback = pendingNotifResult
                pendingNotifResult = null
                if (callback != null) {
                    val granted = grantResults.isNotEmpty() &&
                        grantResults[0] == PackageManager.PERMISSION_GRANTED
                    callback.success(granted)
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        UpiNotificationListener.activeChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
