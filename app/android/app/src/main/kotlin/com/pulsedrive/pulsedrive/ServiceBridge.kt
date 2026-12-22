package com.pulsedrive.pulsedrive

import android.Manifest
import android.app.Activity
import android.content.Context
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
class ServiceBridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    /** The open screen, or null while the app is closed during a trip. */
    var activity: Activity? = null
        set(value) {
            field = value
            if (value == null) {
                pendingPermission?.success(false)
                pendingPermission = null
            }
        }
    private val channel = MethodChannel(messenger, "pulsedrive/service")
    private var pendingPermission: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> try {
                // Android 14+ kills an app that starts this service type without the
                // Bluetooth permission, so refuse before asking it to.
                if (!bluetoothAllowed()) throw SecurityException("Nearby devices permission is missing.")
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
                context.stopService(Intent(context, RecordingService::class.java))
                result.success(null)
            }
            "notificationsAllowed" -> result.success(notificationsAllowed())
            "requestNotifications" -> {
                if (notificationsAllowed()) {
                    result.success(true)
                } else if (pendingPermission != null) {
                    result.error("busy", "A permission request is already open.", null)
                } else {
                    val screen = activity ?: return result.success(false)
                    pendingPermission = result
                    screen.requestPermissions(
                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                        NOTIFICATION_REQUEST,
                    )
                }
            }
            "batteryUnrestricted" -> result.success(batteryUnrestricted())
            "requestBatteryUnrestricted" -> {
                if (!batteryUnrestricted()) {
                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        .setData(Uri.parse("package:${context.packageName}"))
                    try {
                        context.startActivity(intent)
                    } catch (_: Exception) {
                        context.startActivity(
                            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                    }
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun send(action: String, text: String?, foreground: Boolean) {
        val intent = Intent(context, RecordingService::class.java)
            .setAction(action)
            .putExtra(RecordingService.EXTRA_TEXT, text ?: "Connected")
        if (foreground && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
    }

    private fun notificationsAllowed(): Boolean = Build.VERSION.SDK_INT < 33 ||
        context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
        PackageManager.PERMISSION_GRANTED

    private fun bluetoothAllowed(): Boolean = Build.VERSION.SDK_INT < 31 ||
        context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
        PackageManager.PERMISSION_GRANTED

    private fun batteryUnrestricted(): Boolean {
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return power.isIgnoringBatteryOptimizations(context.packageName)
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
