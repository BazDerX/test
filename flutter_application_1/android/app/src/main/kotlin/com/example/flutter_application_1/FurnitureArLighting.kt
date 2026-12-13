package com.example.flutter_application_1

import android.util.Log
import com.google.android.filament.IndirectLight
import com.google.android.filament.LightManager
import com.google.ar.core.Frame
import com.google.ar.core.LightEstimate
import dev.romainguy.kotlin.math.Float4
import io.github.sceneview.ar.ARSceneView
import io.github.sceneview.math.Direction
import io.github.sceneview.node.LightNode
import kotlin.math.exp
import kotlin.math.sqrt

/** Owns its lights and keeps SceneView's camera background and neutral reflections. */
class FurnitureArLighting(private val sceneView: ARSceneView) {
    // ARSceneView 2.3.0 creates its default AR environment without an indirect light.
    private val originalEnvironment = sceneView.environment
    private val neutralEnvironment = sceneView.environmentLoader.createKTX1Environment(
        "environments/neutral/neutral_ibl.ktx", null,
    )
    private val neutral = checkNotNull(neutralEnvironment.indirectLight)
    private val neutralReflections = neutral.reflectionsTexture
    private var estimatedIndirect: IndirectLight? = null
    private val fill: LightNode
    private val main = sceneView.mainLightNode
    private val baseIntensity = main?.intensity ?: 100_000f
    private val baseColor = main?.color ?: Float4(1f, 1f, 1f, 1f)
    private val baseDirection = main?.lightDirection ?: Direction(0f, -1f, 0f)
    private var previousTime = 0L
    private var lastValidTime = 0L
    private var lastAmbientTime = 0L
    private var filteredSh: FloatArray? = null
    private var usingEstimate = false
    private var ambientAvailable = true

    init {
        // SceneView 2.3.0 multiplies the current light by each estimate; keep an immutable baseline.
        sceneView.lightEstimator?.isEnabled = false
        main?.isShadowCaster = true
        neutral.intensity = 30_000f
        sceneView.environment = neutralEnvironment
        sceneView.environmentLoader.destroyEnvironment(originalEnvironment)
        fill = LightNode(sceneView.engine, LightManager.Type.DIRECTIONAL) {
            color(1f, 1f, 1f)
            intensity(18_000f)
            direction(0.55f, -0.6f, 0.55f)
            castShadows(false)
        }
        sceneView.addChildNode(fill)
        Log.i("SanaaAR", "Lighting: explicit neutral KTX reflections and irradiance; ARCore HDR direct and ambient enabled")
    }

    fun update(frame: Frame) {
        val now = frame.timestamp
        if (now <= 0L) return
        val elapsed = if (previousTime > 0L) ((now - previousTime) / 1e9f).coerceIn(0f, 0.25f) else 0f
        previousTime = now
        val blend = 1f - exp(-elapsed / 0.6f)
        val estimate = frame.lightEstimate
        val valid = estimate.state == LightEstimate.State.VALID
        if (valid) {
            lastValidTime = now
            if (!usingEstimate) Log.i("SanaaAR", "Lighting: HDR estimate available")
            usingEstimate = true
            val rgb = estimate.environmentalHdrMainLightIntensity
            val direction = estimate.environmentalHdrMainLightDirection
            if (rgb.size == 3 && rgb.all { it.isFinite() && it >= 0f } &&
                direction.size == 3 && direction.all { it.isFinite() }) {
                val maxChannel = rgb.maxOrNull() ?: 0f
                val length = sqrt(direction.sumOf { (it * it).toDouble() }).toFloat()
                main?.let { light ->
                    if (maxChannel > 0.0001f) {
                        // Conservative relative response, always calculated from the original light.
                        val multiplier = sqrt(maxChannel.coerceIn(0.09f, 2.25f))
                        light.intensity += (baseIntensity * multiplier - light.intensity) * blend
                        val old = light.color
                        light.color = Float4(
                            old.x + (baseColor.x * (rgb[0] / maxChannel).coerceIn(0.25f, 1f) - old.x) * blend,
                            old.y + (baseColor.y * (rgb[1] / maxChannel).coerceIn(0.25f, 1f) - old.y) * blend,
                            old.z + (baseColor.z * (rgb[2] / maxChannel).coerceIn(0.25f, 1f) - old.z) * blend,
                            baseColor.w,
                        )
                    }
                    if (length > 0.0001f && length.isFinite()) {
                        val old = light.lightDirection
                        val x = old.x + (-direction[0] / length - old.x) * blend
                        val y = old.y + (-direction[1] / length - old.y) * blend
                        val z = old.z + (-direction[2] / length - old.z) * blend
                        val magnitude = sqrt(x * x + y * y + z * z)
                        if (magnitude > 0.0001f) light.lightDirection = Direction(x / magnitude, y / magnitude, z / magnitude)
                    }
                }
            }
            if (ambientAvailable && now - lastAmbientTime >= 500_000_000L) {
                lastAmbientTime = now
                try {
                    updateAmbient(estimate)
                } catch (error: Exception) {
                    // A failed optional lighting feature must not terminate the AR scene.
                    ambientAvailable = false
                    Log.w("SanaaAR", "HDR ambient unavailable; using neutral lighting", error)
                    sceneView.indirectLight = neutral
                    estimatedIndirect?.let(sceneView.engine::destroyIndirectLight)
                    estimatedIndirect = null
                    filteredSh = null
                }
            }
        } else if (lastValidTime == 0L || now - lastValidTime > 2_000_000_000L) {
            if (usingEstimate) Log.i("SanaaAR", "Lighting: estimate unavailable; returning to neutral")
            usingEstimate = false
            main?.let { light ->
                light.intensity += (baseIntensity - light.intensity) * blend
                val old = light.color
                light.color = Float4(old.x + (baseColor.x - old.x) * blend, old.y + (baseColor.y - old.y) * blend, old.z + (baseColor.z - old.z) * blend, baseColor.w)
                val d = light.lightDirection
                light.lightDirection = Direction(d.x + (baseDirection.x - d.x) * blend, d.y + (baseDirection.y - d.y) * blend, d.z + (baseDirection.z - d.z) * blend)
            }
            if (estimatedIndirect != null) {
                sceneView.indirectLight = neutral
                estimatedIndirect?.let(sceneView.engine::destroyIndirectLight)
                estimatedIndirect = null
                filteredSh = null
            }
        }
    }

    private fun updateAmbient(estimate: LightEstimate) {
        val reflections = neutralReflections ?: return
        val sh = estimate.environmentalHdrAmbientSphericalHarmonics
        if (sh.size != 27 || sh.any { !it.isFinite() || kotlin.math.abs(it) > 100f } ||
            sh.take(3).all { it <= 0.0001f }) return
        // ARCore / Filament irradiance basis conversion (no 6/7 swap).
        val factors = floatArrayOf(0.282095f, -0.325735f, 0.325735f, -0.325735f, 0.273137f, -0.273137f, 0.078848f, -0.273137f, 0.136569f)
        val previous = filteredSh
        val filtered = FloatArray(27) { index ->
            // Mix in a neutral DC term so a weak or strongly directional estimate cannot
            // take away all diffuse fill. Keep the neutral studio cubemap for PBR reflections.
            val value = sh[index] * factors[index / 3] * 0.65f + if (index < 3) 0.12f else 0f
            if (previous == null) value else previous[index] + (value - previous[index]) * 0.35f
        }
        val replacement = IndirectLight.Builder().reflections(reflections).irradiance(3, filtered)
            .intensity(neutral.intensity).build(sceneView.engine)
        sceneView.indirectLight = replacement
        estimatedIndirect?.let(sceneView.engine::destroyIndirectLight)
        estimatedIndirect = replacement
        filteredSh = filtered
    }

    fun destroy() {
        sceneView.removeChildNode(fill)
        fill.destroy()
        sceneView.indirectLight = null
        estimatedIndirect?.let(sceneView.engine::destroyIndirectLight)
        estimatedIndirect = null
        sceneView.environment = io.github.sceneview.environment.Environment()
        sceneView.environmentLoader.destroyEnvironment(neutralEnvironment)
        neutralReflections?.let(sceneView.engine::destroyTexture)
    }
}
