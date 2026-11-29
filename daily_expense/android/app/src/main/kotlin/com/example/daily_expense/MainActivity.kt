package com.example.daily_expense

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.daily_expense/upi_listener"
    private val smsPermissionRequestCode = 4102
    private val notifPermissionRequestCode = 4103

    private var pendingSmsResult: MethodChannel.Result? = null
    private var pendingNotifResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ExpenseNotificationHelper.ensureChannels(applicationContext)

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
                    val granted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECEIVE_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    result.success(granted)
                }

                "requestSmsPermission" -> {
                    val alreadyGranted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECEIVE_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    if (alreadyGranted) {
                        result.success("granted")
                        return@setMethodCallHandler
                    }
                    if (pendingSmsResult != null) {
                        result.error("IN_PROGRESS", "Permission request already running.", null)
                        return@setMethodCallHandler
                    }
                    pendingSmsResult = result
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(Manifest.permission.RECEIVE_SMS),
                        smsPermissionRequestCode
                    )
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
                        notifPermissionRequestCode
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
                    val items = UpiNotificationListener.consumePending(applicationContext)
                    result.success(items)
                }

                else -> result.notImplemented()
            }
        }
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
        if (requestCode == smsPermissionRequestCode) {
            val callback = pendingSmsResult
            pendingSmsResult = null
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
        } else if (requestCode == notifPermissionRequestCode) {
            val callback = pendingNotifResult
            pendingNotifResult = null
            if (callback != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                callback.success(granted)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        UpiNotificationListener.activeChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
