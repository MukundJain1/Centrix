package com.example.daily_expense

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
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
    private var pendingSmsResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        UpiNotificationListener.activeChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}