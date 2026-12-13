package com.example.flutter_application_1

import io.github.sceneview.math.Position
import org.junit.Assert.assertNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FurnitureArGeometryTest {
    @Test
    fun placementUsesHorizontalForwardAndEstimatedFloor() {
        val camera = Position(1f, 2f, -1f)
        val point = checkNotNull(placementTarget(camera, Position(0.3f, -0.8f, -0.4f)))
        assertEquals(2.08f, point.x, 0.001f)
        assertEquals(0.7f, point.y, 0.001f)
        assertEquals(-2.44f, point.z, 0.001f)
        assertNull(placementTarget(camera, Position(0f, -1f, 0f)))
    }

    @Test
    fun dragRejectsParallelBehindAndDistantIntersections() {
        val eye = Position(1f, 2f, 3f)
        assertNull(intersectBase(eye, Position(1f, 0f, 0f), 1f))
        assertNull(intersectBase(eye, Position(0f, 1f, 0f), 1f))
        assertNull(intersectBase(eye, Position(0f, -0.01f, -1f), 1f))
        val hit = checkNotNull(intersectBase(eye, Position(0f, -0.6f, -0.8f), 0.5f))
        assertEquals(0.5f, hit.y, 0.001f)
        assertEquals(1f, hit.z, 0.001f)
    }

    @Test
    fun verifiedDimensionsCorrectAuthoredUnitsUniformly() {
        assertEquals(0.01f, uniformFurnitureScale(
            floatArrayOf(64f, 69f, 53.5f),
            floatArrayOf(0.64f, 0.69f, 0.535f),
        ), 0.0001f)
    }

    @Test
    fun incompatibleGeometryAndUnknownDimensionsKeepAuthoredProportions() {
        val bounds = floatArrayOf(1f, 1f, 1f)
        assertEquals(1f, uniformFurnitureScale(bounds, floatArrayOf(0.4f, 1.2f, 2f)), 0f)
        assertEquals(1f, uniformFurnitureScale(bounds, FloatArray(3) { Float.NaN }), 0f)
    }

    @Test
    fun twistingAcrossAngleDiscontinuityStaysContinuous() {
        assertEquals(2f, rotationDelta(179f, -179f), 0.001f)
        assertEquals(-2f, rotationDelta(-179f, 179f), 0.001f)
        assertEquals(37f, rotationDelta(10f, 47f), 0.001f)
        assertEquals(90f, touchAngle(0f, 0f, 0f, 1f), 0.001f)
    }

    @Test
    fun onlyEstimatedHeightIsMarkedApproximate() {
        assertTrue(ArPlacementSurface.WORLD.isApproximate)
        assertFalse(ArPlacementSurface.FLOOR.isApproximate)
    }
}
