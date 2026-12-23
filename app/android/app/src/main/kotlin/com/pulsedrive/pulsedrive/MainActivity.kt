// Adapted, with credit, from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// android/app/src/main/kotlin/com/example/autopulse_ai/MainActivity.kt.
// PulseDrive change: the engine and the bridges live in PulseEngine.
package com.pulsedrive.pulsedrive

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = PulseEngine.engine(context)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PulseEngine.attach(this)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        PulseEngine.detach(this)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        PulseEngine.onPermissionResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        super.onDestroy()
        if (isFinishing) PulseEngine.releaseIfIdle()
    }
}
