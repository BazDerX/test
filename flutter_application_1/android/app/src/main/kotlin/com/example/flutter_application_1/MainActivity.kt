package com.example.flutter_application_1

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var arChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "sanaa/photo_placement",
            PhotoPlacementViewFactory(flutterEngine.dartExecutor.binaryMessenger),
        )
        arChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sanaa/furniture_ar")
        arChannel?.setMethodCallHandler { call, result ->
            if (call.method != "open") {
                result.notImplemented()
            } else {
                try {
                    startActivity(Intent(this, FurnitureArActivity::class.java))
                    result.success(null)
                } catch (error: Exception) {
                    result.error("ar_launch_failed", error.message, null)
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        arChannel?.setMethodCallHandler(null)
        arChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
