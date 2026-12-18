package com.pulsedrive.pulsedrive

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Dart side: lib/services/background/background_service.dart. */
class ServiceBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "pulsedrive/service")
    private var pendingPermission: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> try {
                send(RecordingService.ACTION_START, call.argument<String>("text"), foreground = true)
                result.success(null)
            } catch (error: Exception) {
                // Android 12+ refuses to start it from the background.
                result.error("SERVICE_REFUSED", error.message, null)
            }
            "update" -> try {
                send(RecordingService.ACTION_UPDATE, call.argument<String>("text"), foreground = false)
                result.success(null)
            } catch (error: Exception) {
                result.error("SERVICE_REFUSED", error.message, null)
            }
            "stop" -> {
                activity.stopService(Intent(activity, RecordingService::class.java))
                result.success(null)
            }
            "notificationsAllowed" -> result.success(notificationsAllowed())
            "requestNotifications" -> {
                if (notificationsAllowed()) {
                    result.success(true)
                } else if (pendingPermission != null) {
                    result.error("busy", "A permission request is already open.", null)
                } else {
                    pendingPermission = result
                    activity.requestPermissions(
                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                        NOTIFICATION_REQUEST,
                    )
                }
            }
            "batteryUnrestricted" -> result.success(batteryUnrestricted())
            "requestBatteryUnrestricted" -> {
                if (!batteryUnrestricted()) {
                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                        .setData(Uri.parse("package:${activity.packageName}"))
                    try {
                        activity.startActivity(intent)
                    } catch (_: Exception) {
                        activity.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    }
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun send(action: String, text: String?, foreground: Boolean) {
        val intent = Intent(activity, RecordingService::class.java)
            .setAction(action)
            .putExtra(RecordingService.EXTRA_TEXT, text ?: "Connected")
        if (foreground && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activity.startForegroundService(intent)
        } else {
            activity.startService(intent)
        }
    }

    private fun notificationsAllowed(): Boolean = Build.VERSION.SDK_INT < 33 ||
        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
        PackageManager.PERMISSION_GRANTED

    private fun batteryUnrestricted(): Boolean {
        val power = activity.getSystemService(Activity.POWER_SERVICE) as PowerManager
        return power.isIgnoringBatteryOptimizations(activity.packageName)
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != NOTIFICATION_REQUEST) return
        pendingPermission?.success(grants.isNotEmpty() && grants[0] == PackageManager.PERMISSION_GRANTED)
        pendingPermission = null
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pendingPermission?.success(false)
        pendingPermission = null
    }

    companion object {
        private const val NOTIFICATION_REQUEST = 7002
    }
}
