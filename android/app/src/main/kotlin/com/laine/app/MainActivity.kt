package com.laine.app

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Crisis-card "Call" buttons open the dialer with the number filled in.
        // ACTION_DIAL needs no CALL_PHONE permission and never places the call itself.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.laine.app/dial")
            .setMethodCallHandler { call, result ->
                if (call.method == "dial") {
                    val number = (call.arguments as? String)?.filter { it.isDigit() || it == '+' }
                    if (number.isNullOrEmpty()) {
                        result.error("bad_number", "No number", null)
                    } else {
                        try {
                            startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number")))
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("no_dialer", e.message, null)
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }
    }
}
