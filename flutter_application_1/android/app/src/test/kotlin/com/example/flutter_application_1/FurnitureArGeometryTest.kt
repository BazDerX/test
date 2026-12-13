package com.example.flutter_application_1

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FurnitureArGeometryTest {
    @Test
    fun anchorNoiseIsIgnoredUntilTheDisplayedPoseNeedsCorrection() {
        assertFalse(placementMoved(0.001f, -0.001f, 0.001f))
        assertTrue(placementMoved(0f, 0f, -0.002f))
        assertTrue(placementMoved(0.0015f, 0.0015f, 0f))
    }

    @Test
    fun depthCorrectionStartsContinuouslyAndFinishesWithoutOvershoot() {
        assertEquals(0f, placementProgress(0L), 0f)
        assertEquals(0.5f, placementProgress(175_000_000L), 0.001f)
        assertEquals(1f, placementProgress(350_000_000L), 0f)
        assertEquals(1f, placementProgress(900_000_000L), 0f)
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
    fun instantTrackingIsStillApproximateUntilConfirmedOnAFloor() {
        assertTrue(ArPlacementSurface.PREVIEW.isApproximate)
        assertEquals(ArPlacementSurface.INSTANT, ArPlacementSurface.INSTANT.refineInstant(false))
        val tracked = ArPlacementSurface.INSTANT.refineInstant(true)
        assertEquals(ArPlacementSurface.WORLD, tracked)
        assertTrue(tracked.isApproximate)
        assertFalse(ArPlacementSurface.FLOOR.isApproximate)
        assertEquals(ArPlacementSurface.FLOOR, ArPlacementSurface.FLOOR.refineInstant(true))
    }
}
