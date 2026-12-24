package com.example.flutter_application_1

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private data class CatalogEntry(val name: String, val path: String, val id: String,
        val thumbnail: String, val category: String, val quality: String, val width: Float, val depth: Float, val height: Float)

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
                    val thumbnailPattern = Regex("^assets/images/[A-Za-z0-9_-]+\\.(png|jpe?g|webp)$", RegexOption.IGNORE_CASE)
                    val models = entries.mapNotNull { entry ->
                        val item = entry as? Map<*, *> ?: return@mapNotNull null
                        val name = (item["name"] as? String)?.trim() ?: return@mapNotNull null
                        val path = item["assetPath"] as? String ?: return@mapNotNull null
                        val thumbnail = item["thumbnailPath"] as? String ?: return@mapNotNull null
                        val category = (item["category"] as? String)?.take(60) ?: return@mapNotNull null
                        val id = (item["productId"] as? String)?.take(200) ?: return@mapNotNull null
                        if (id.isBlank() || category.isBlank() || !thumbnailPattern.matches(thumbnail) || name.isEmpty() || name.length > 100 || !pathPattern.matches(path)) null
                        else {
                            val quality = when {
                                item["modelIsRepresentative"] == true -> "representative"
                                item["dimensionsVerified"] == true -> "verified"
                                item["dimensionsEstimated"] == true -> "estimated"
                                else -> "unverified"
                            }
                            fun dimension(key: String): Float {
                                if (quality != "verified") return Float.NaN
                                val value = (item[key] as? Number)?.toFloat() ?: return Float.NaN
                                return if (value.isFinite() && value > 0f) value else Float.NaN
                            }
                            CatalogEntry(name, path, id, thumbnail, category, quality,
                                dimension("widthM"), dimension("depthM"), dimension("heightM"))
                        }
                    }
                    if (models.isEmpty() || models.size != entries.size || models.size > 100) {
                        result.error("invalid_catalog", "No valid bundled furniture models", null)
                        return@setMethodCallHandler
                    }
                    val initialId = call.argument<String>("initialProductId")
                    if (initialId != null && models.singleOrNull { it.id == initialId } == null) {
                        result.error("invalid_product", "Unknown or ambiguous AR product", null)
                        return@setMethodCallHandler
                    }
                    val intent = Intent(this, FurnitureArActivity::class.java).apply {
                        if (initialId != null) putExtra("initial_product_id", initialId)
                        putStringArrayListExtra("model_names", ArrayList(models.map { it.name }))
                        putStringArrayListExtra("model_paths", ArrayList(models.map { it.path }))
                        putStringArrayListExtra("model_ids", ArrayList(models.map { it.id }))
                        putStringArrayListExtra("model_thumbnails", ArrayList(models.map { it.thumbnail }))
                        putStringArrayListExtra("model_categories", ArrayList(models.map { it.category }))
                        putStringArrayListExtra("model_dimension_quality", ArrayList(models.map { it.quality }))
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
