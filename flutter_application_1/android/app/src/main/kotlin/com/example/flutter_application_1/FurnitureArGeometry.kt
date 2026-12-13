package com.example.flutter_application_1

import android.opengl.Matrix
import com.google.ar.core.Camera
import io.github.sceneview.math.Position
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.sqrt

internal enum class ArPlacementSurface {
    PREVIEW, INSTANT, WORLD, FLOOR;

    val isApproximate get() = this != FLOOR

    fun refineInstant(fullTracking: Boolean): ArPlacementSurface =
        if (this == INSTANT && fullTracking) WORLD else this
}

internal fun uniformFurnitureScale(actual: FloatArray, verified: FloatArray): Float {
    val ratios = actual.indices.mapNotNull { axis ->
        val size = actual[axis]
        val target = verified[axis]
        if (size.isFinite() && size > 0.0001f && target.isFinite() && target > 0f) target / size else null
    }.sorted()
    if (ratios.isEmpty()) return 1f
    val median = (ratios[ratios.size / 2] + ratios[(ratios.size - 1) / 2]) / 2f
    // Reject inconsistent axes, such as an authored model with a different silhouette.
    return if (median.isFinite() && ratios.all { abs(it / median - 1f) <= 0.12f }) median else 1f
}

internal fun placementProgress(elapsedNs: Long): Float {
    val t = (elapsedNs / 350_000_000f).coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

// Compare against the displayed pose so small corrections accumulate.
internal fun placementMoved(x: Float, y: Float, z: Float): Boolean =
    x * x + y * y + z * z >= 0.002f * 0.002f

internal fun rotationDelta(previous: Float, next: Float): Float =
    ((next - previous + 540f) % 360f) - 180f

internal class ArViewport {
    private val projection = FloatArray(16)
    private val view = FloatArray(16)
    private val combined = FloatArray(16)
    private val inverse = FloatArray(16)
    private var width = 0
    private var height = 0
    private var valid = false
    private var origin = Position(0f, 0f, 0f)

    fun update(camera: Camera, width: Int, height: Int) {
        this.width = width
        this.height = height
        camera.getProjectionMatrix(projection, 0, 0.05f, 100f)
        val pose = camera.displayOrientedPose
        pose.inverse().toMatrix(view, 0)
        origin = Position(pose.tx(), pose.ty(), pose.tz())
        Matrix.multiplyMM(combined, 0, projection, 0, view, 0)
        valid = width > 0 && height > 0 && Matrix.invertM(inverse, 0, combined, 0)
    }

    fun distanceTo(point: Position): Float {
        val difference = point - origin
        return sqrt(difference.x * difference.x + difference.y * difference.y + difference.z * difference.z)
    }

    fun atDistance(x: Float, y: Float, distance: Float): Position? {
        val direction = direction(x, y) ?: return null
        return origin + direction * distance
    }

    fun horizontal(x: Float, y: Float, elevation: Float): Position? {
        val direction = direction(x, y) ?: return null
        if (abs(direction.y) < 0.001f) return null
        val distance = (elevation - origin.y) / direction.y
        if (distance !in 0.15f..12f) return null
        return origin + direction * distance
    }

    fun project(point: Position): Pair<Float, Float>? {
        if (!valid) return null
        val result = FloatArray(4)
        Matrix.multiplyMV(result, 0, combined, 0, floatArrayOf(point.x, point.y, point.z, 1f), 0)
        if (result[3] < 0.05f) return null
        return (result[0] / result[3] + 1f) * width / 2f to (1f - result[1] / result[3]) * height / 2f
    }

    private fun direction(x: Float, y: Float): Position? {
        if (!valid) return null
        val result = FloatArray(4)
        Matrix.multiplyMV(result, 0, inverse, 0, floatArrayOf(2f * x / width - 1f, 1f - 2f * y / height, 1f, 1f), 0)
        if (abs(result[3]) < 0.00001f) return null
        val vector = Position(result[0] / result[3], result[1] / result[3], result[2] / result[3]) - origin
        val length = sqrt(vector.x * vector.x + vector.y * vector.y + vector.z * vector.z)
        return if (length > 0.00001f) vector / length else null
    }
}

internal fun touchAngle(x1: Float, y1: Float, x2: Float, y2: Float): Float =
    Math.toDegrees(atan2((y2 - y1).toDouble(), (x2 - x1).toDouble())).toFloat()
