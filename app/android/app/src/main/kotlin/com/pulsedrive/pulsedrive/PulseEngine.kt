package com.pulsedrive.pulsedrive

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine

/**
 * The one Flutter engine of the app. A normal Flutter screen destroys its engine when
 * it closes, which would stop polling in the middle of a trip. This engine belongs to
 * the process instead: swiping the app away closes only the screen, and
 * [RecordingService] keeps the process alive until the drive ends.
 */
object PulseEngine {
    private class Parts(
        val engine: FlutterEngine,
        val bluetooth: ElmBluetoothBridge,
        val service: ServiceBridge,
    )

    private var parts: Parts? = null
    private var screen: MainActivity? = null

    fun engine(context: Context): FlutterEngine {
        parts?.let { return it.engine }
        val app = context.applicationContext
        // Dart starts when the first screen attaches, after the bridges are in place.
        val engine = FlutterEngine(app)
        val messenger = engine.dartExecutor.binaryMessenger
        parts = Parts(engine, ElmBluetoothBridge(app, messenger), ServiceBridge(app, messenger))
        return engine
    }

    fun attach(activity: MainActivity) = setScreen(activity)

    fun detach(activity: MainActivity) {
        // A new screen may already have replaced this one.
        if (screen === activity) setScreen(null)
    }

    private fun setScreen(activity: MainActivity?) {
        screen = activity
        parts?.bluetooth?.activity = activity
        parts?.service?.activity = activity
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        parts?.bluetooth?.onPermissionResult(requestCode, grants)
        parts?.service?.onPermissionResult(requestCode, grants)
    }

    /** The app was closed. Without a connection to keep, free everything. */
    fun releaseIfIdle() {
        if (screen != null || RecordingService.running) return
        val old = parts ?: return
        parts = null
        old.bluetooth.dispose()
        old.service.dispose()
        old.engine.destroy()
    }
}
