// Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// android/app/src/main/kotlin/com/example/autopulse_ai/MainActivity.kt.
// PulseDrive Step 3 adds the foreground-service bridge.
package com.pulsedrive.pulsedrive

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bluetooth: ElmBluetoothBridge? = null
    private var service: ServiceBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bluetooth = ElmBluetoothBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        service = ServiceBridge(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        bluetooth?.onPermissionResult(requestCode, grantResults)
        service?.onPermissionResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        bluetooth?.dispose()
        service?.dispose()
        super.onDestroy()
    }
}
