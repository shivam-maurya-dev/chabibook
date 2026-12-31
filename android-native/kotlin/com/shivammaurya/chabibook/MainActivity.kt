package com.shivammaurya.chabibook

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * FlutterFragmentActivity is required for the BiometricPrompt
 * CryptoObject flow (plain FlutterActivity cannot host it).
 * FLAG_SECURE is ON by default: no screenshots, no screen recording,
 * blank preview in Recents. Dart can toggle via setFlagSecure.
 */
class MainActivity : FlutterFragmentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chabibook/native"
        ).setMethodCallHandler(NativeChannelHandler(this))
    }
}
