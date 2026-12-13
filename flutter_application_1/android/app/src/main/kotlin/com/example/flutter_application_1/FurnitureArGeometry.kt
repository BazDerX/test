package com.example.flutter_application_1

import android.opengl.Matrix
import com.google.ar.core.Camera
import io.github.sceneview.math.Position
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.sqrt

internal enum class ArPlacementSurface {
    WORLD, FLOOR;

    val isApproximate get() = this == WORLD
}

internal fun placementTarget(camera: Position, forward: Position): Position? {
    val length = sqrt(forward.x * forward.x + forward.z * forward.z)
    if (!length.isFinite() || length < 0.001f) return null
    return Position(camera.x + 1.8f * forward.x / length, camera.y - 1.3f,
        camera.z + 1.8f * forward.z / length)
}

internal fun intersectBase(origin: Position, direction: Position, elevation: Float): Position? {
    if (abs(direction.y) < 0.001f) return null
    val distance = (elevation - origin.y) / direction.y
    if (distance !in 0.01f..12f) return null
    val hit = origin + direction * distance
    return hit.takeIf { it.x.isFinite() && it.z.isFinite() }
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

internal fun rotationDelta(previous: Float, next: Float): Float =
    ((next - previous + 540f) % 360f) - 180f

internal class ArViewport {
    private val projection = FloatArray(16)
    private val view = FloatArray(16)
    private val combined = FloatArray(16)
    private var width = 0
    private var height = 0
    private var valid = false

    fun update(camera: Camera, width: Int, height: Int) {
        this.width = width
        this.height = height
        camera.getProjectionMatrix(projection, 0, 0.05f, 100f)
        val pose = camera.displayOrientedPose
        pose.inverse().toMatrix(view, 0)
        Matrix.multiplyMM(combined, 0, projection, 0, view, 0)
        valid = width > 0 && height > 0
    }

    fun project(point: Position): Pair<Float, Float>? {
        if (!valid) return null
        val result = FloatArray(4)
        Matrix.multiplyMV(result, 0, combined, 0, floatArrayOf(point.x, point.y, point.z, 1f), 0)
        if (result[3] < 0.05f) return null
        return (result[0] / result[3] + 1f) * width / 2f to (1f - result[1] / result[3]) * height / 2f
    }

}

internal fun touchAngle(x1: Float, y1: Float, x2: Float, y2: Float): Float =
    Math.toDegrees(atan2((y2 - y1).toDouble(), (x2 - x1).toDouble())).toFloat()
