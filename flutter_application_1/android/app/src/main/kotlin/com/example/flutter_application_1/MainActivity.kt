package com.example.flutter_application_1

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private data class CatalogEntry(val name: String, val path: String, val id: String,
        val width: Float, val depth: Float, val height: Float)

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
                    val entries = call.argument<List<*>>("models") ?: emptyList<Any>()
                    val pathPattern = Regex("^assets/models/[A-Za-z0-9_-]+\\.glb$")
                    val models = entries.mapNotNull { entry ->
                        val item = entry as? Map<*, *> ?: return@mapNotNull null
                        val name = (item["name"] as? String)?.trim() ?: return@mapNotNull null
                        val path = item["assetPath"] as? String ?: return@mapNotNull null
                        if (name.isEmpty() || name.length > 100 || !pathPattern.matches(path)) null
                        else {
                            fun dimension(key: String): Float {
                                val value = (item[key] as? Number)?.toFloat() ?: return Float.NaN
                                return if (value.isFinite() && value > 0f) value else Float.NaN
                            }
                            CatalogEntry(name, path, (item["productId"] as? String)?.take(200) ?: "",
                                dimension("widthM"), dimension("depthM"), dimension("heightM"))
                        }
                    }
                    if (models.isEmpty() || models.size != entries.size || models.size > 100) {
                        result.error("invalid_catalog", "No valid bundled furniture models", null)
                        return@setMethodCallHandler
                    }
                    val intent = Intent(this, FurnitureArActivity::class.java).apply {
                        putStringArrayListExtra("model_names", ArrayList(models.map { it.name }))
                        putStringArrayListExtra("model_paths", ArrayList(models.map { it.path }))
                        putStringArrayListExtra("model_ids", ArrayList(models.map { it.id }))
                        putExtra("model_widths_m", models.map { it.width }.toFloatArray())
                        putExtra("model_depths_m", models.map { it.depth }.toFloatArray())
                        putExtra("model_heights_m", models.map { it.height }.toFloatArray())
                    }
                    startActivity(intent)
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
