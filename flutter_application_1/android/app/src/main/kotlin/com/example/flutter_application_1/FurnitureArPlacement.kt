package com.example.flutter_application_1

import android.content.Context
import android.os.SystemClock
import android.util.Log
import android.view.MotionEvent
import com.google.android.filament.gltfio.FilamentAsset
import com.google.ar.core.Anchor
import com.google.ar.core.Frame
import com.google.ar.core.HitResult
import com.google.ar.core.InstantPlacementPoint
import com.google.ar.core.Plane
import com.google.ar.core.Pose
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import io.flutter.FlutterInjector
import io.github.sceneview.ar.ARSceneView
import io.github.sceneview.math.Position
import io.github.sceneview.math.Rotation
import io.github.sceneview.math.Scale
import io.github.sceneview.node.ModelNode
import io.github.sceneview.node.Node
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import kotlin.math.abs
import kotlin.math.max

internal fun flutterAsset(path: String): String =
    FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(path)

internal fun validFurnitureModel(context: Context, product: ArFurniture): Boolean = try {
    context.assets.open(flutterAsset(product.model)).use { input ->
        val size = input.available()
        val bytes = ByteArray(12)
        var offset = 0
        while (offset < bytes.size) {
            val count = input.read(bytes, offset, bytes.size - offset)
            if (count < 0) break
            offset += count
        }
        val header = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        offset == 12 && header.int == 0x46546c67 && header.int == 2 && header.int == size && size > 20
    }
} catch (error: IOException) {
    Log.w("SanaaAR", "Missing bundled model: " + product.model, error)
    false
}

internal class FurnitureArPlacement(
    private val scene: ARSceneView,
    private val scope: CoroutineScope,
    private val onSelection: (ArFurniture?) -> Unit,
    private val onLoading: (Boolean) -> Unit,
    private val onMessage: (String) -> Unit,
    private val onPlacementStatus: (ArPlacementSurface?) -> Unit,
    private val onOutline: (List<Pair<Float, Float>>) -> Unit,
) {
    private class SharedModel(val asset: FilamentAsset) {
        val reusable = ArrayDeque<ModelNode>()
        var inUse = 0
    }

    private class Placed(
        val id: Int,
        val product: ArFurniture,
        val shared: SharedModel,
        val pivot: Node,
        val model: ModelNode,
        val footprintX: Float,
        val footprintZ: Float,
        val distance: Float,
    ) {
        var angle = 0f
        var anchor: Anchor? = null
        var instant: InstantPlacementPoint? = null
        var surface = ArPlacementSurface.PREVIEW
        var screenX = 0.5f
        var screenY = 0.60f
        var positioned = false
        var transitionFrom: Position? = null
        var transitionStart = 0L
        var anchorState: TrackingState? = null
        var anchorCount = 0
        var nextAnchorAttempt = 0L
        var dragNeedsAnchor = false
    }

    private class Gesture(val item: Placed?) {
        var offset: Position? = null
        var angle: Float? = null
        var dragHeight: Float? = null
        var dragDistance = 0f
        var twisting = false
        var dragging = false
        var pointerId = -1
        var startX = 0f
        var startY = 0f
    }

    private val projection = ArViewport()
    private val placements = mutableListOf<Placed>()
    private val assets = mutableMapOf<String, SharedModel>()
    private var selected: Placed? = null
    private var gesture: Gesture? = null
    private var read: Job? = null
    private var loading: ArFurniture? = null
    private var uploading: FilamentAsset? = null
    private var loadStarted = 0L
    private var nextId = 1
    private var frameTime = 0L
    private var cameraTracking = false
    private var lastFloorSample = 0L
    private var floors = emptyList<Plane>()
    private var lastAdd = 0L
    private var lastAddedId: String? = null
    private val loader = scene.modelLoader
    private val modelReadLock = Mutex()
    private val touchSlop = android.view.ViewConfiguration.get(scene.context).scaledTouchSlop

    private fun logNodes(action: String, item: Placed) {
        val count = placements.sumOf { it.pivot.childNodes.count { node -> node is ModelNode } }
        Log.i("SanaaAR", "$action id=${item.id} product=${item.product.id} " +
            "node=${System.identityHashCode(item.model)} instances=${placements.size} nodes=$count")
    }

    private var sampleStart = 0L
    private var frames = 0
    private var worstGap = 0L

    private fun recordFrame(now: Long) {
        if (sampleStart == 0L || now - frameTime > 2_000_000_000L) {
            sampleStart = now
            frames = 0
            worstGap = 0L
            return
        }
        frames++
        worstGap = maxOf(worstGap, now - frameTime)
        if (now - sampleStart >= 5_000_000_000L) {
            Log.d("SanaaAR", "cameraFps=${frames * 1_000_000_000L / (now - sampleStart)} " +
                "maxGapMs=${worstGap / 1_000_000L} instances=${placements.size} loading=${loading?.id}")
            sampleStart = 0L
        }
    }

    fun add(product: ArFurniture) {
        val now = SystemClock.elapsedRealtime()
        if (loading?.id == product.id || (lastAddedId == product.id && now - lastAdd < 450L)) return
        if (placements.size >= 8) {
            onMessage("8 хүртэл тавилга байрлуулна.")
            return
        }
        cancelLoad()
        loading = product
        loadStarted = now
        onLoading(true)
        val cached = assets[product.model]
        if (cached != null) {
            complete(product, cached)
            return
        }
        read = scope.launch {
            try {
                val data = withContext(Dispatchers.IO) {
                    modelReadLock.withLock { modelData(product.model) }
                }
                if (loading != product) return@launch
                val asset = checkNotNull(loader.assetLoader.createAsset(data))
                uploading = asset
                check(asset.resourceUris.isEmpty()) { "AR models must bundle their resources" }
                check(loader.resourceLoader.asyncBeginLoad(asset)) { "Filament rejected GLB resources" }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                loadFailed(product, error)
            }
        }
    }

    private suspend fun modelData(path: String): ByteBuffer {
        val key = flutterAsset(path)
        return try {
            val file = scene.context.assets.openFd(key)
            file.createInputStream().use { input ->
                input.channel.map(FileChannel.MapMode.READ_ONLY, file.startOffset, file.length)
            }
        } catch (_: IOException) {
            scene.context.assets.open(key).use { input ->
                val data = ByteBuffer.allocateDirect(input.available())
                val chunk = ByteArray(64 * 1024)
                val job = currentCoroutineContext()
                while (true) {
                    job.ensureActive()
                    val size = input.read(chunk)
                    if (size == -1) break
                    data.put(chunk, 0, size)
                }
                data.flip()
                data
            }
        }
    }

    private fun complete(product: ArFurniture, shared: SharedModel) {
        try {
            val model = shared.reusable.removeFirstOrNull() ?: ModelNode(
                if (shared.inUse == 0) shared.asset.instance else checkNotNull(loader.createInstance(shared.asset)),
                autoAnimate = false,
            )
            val center = model.center
            val half = model.halfExtent
            val size = model.extents
            val actual = floatArrayOf(size.x, size.y, size.z)
            check(actual.all { it.isFinite() && it > 0.0001f }) { "Invalid furniture bounds" }
            val factor = uniformFurnitureScale(actual, product.dimensions)
            val corrected = actual.map { it * factor }
            val mismatch = product.dimensions.indices.any { i ->
                val expected = product.dimensions[i]
                expected.isFinite() && abs(expected - corrected[i]) > max(0.02f, expected * 0.05f)
            }
            val level = if (mismatch) Log.WARN else Log.INFO
            Log.println(level, "SanaaAR", "Model " + product.id + " authored=" + actual.contentToString() +
                " loadMs=" + (SystemClock.elapsedRealtime() - loadStarted) + " expected=" + product.dimensions.contentToString() + " uniformScale=" + factor + " rendered=" + corrected)
            model.position = Position(-center.x * factor, (half.y - center.y) * factor, -center.z * factor)
            model.scale = Scale(factor, factor, factor)
            model.isEditable = false
            model.isSmoothTransformEnabled = false
            model.isShadowCaster = false
            val pivot = Node(scene.engine).apply {
                isEditable = false
                isSmoothTransformEnabled = false
                isTouchable = false
                isVisible = false
                addChildNode(model)
            }
            scene.addChildNode(pivot)
            val item = Placed(
                nextId++, product, shared, pivot, model, corrected[0] / 2f, corrected[2] / 2f,
                (maxOf(corrected[0], corrected[1], corrected[2]) * 1.6f).coerceIn(1.5f, 4.5f),
            )
            shared.inUse++
            placements += item
            logNodes("added", item)
            lastAddedId = product.id
            lastAdd = SystemClock.elapsedRealtime()
            select(item)
            loading = null
            onLoading(false)
        } catch (error: Exception) {
            loadFailed(product, error)
            releaseUnused(product.model, shared)
        }
    }

    private fun loadFailed(product: ArFurniture, error: Exception) {
        Log.w("SanaaAR", "GLB load failed: " + product.id, error)
        cancelLoad()
        onMessage("3D загварыг ачаалж чадсангүй.")
    }

    private fun cancelLoad() {
        read?.cancel()
        read = null
        uploading?.let {
            loader.resourceLoader.asyncCancelLoad()
            loader.assetLoader.destroyAsset(it)
        }
        uploading = null
        loading = null
        onLoading(false)
    }

    fun update(session: Session, frame: Frame) {
        if (frame.timestamp == 0L) return
        val now = frame.timestamp
        if (now == frameTime) return
        recordFrame(now)
        frameTime = now
        projection.update(frame.camera, scene.width, scene.height)
        val tracking = frame.camera.trackingState == TrackingState.TRACKING
        if (tracking != cameraTracking) {
            cameraTracking = tracking
            if (!tracking) {
                gesture = null
                floors = emptyList()
                lastFloorSample = 0L
            } else {
                placements.filter { it.anchor != null && !it.dragNeedsAnchor }
                    .forEach { beginTransition(it, now) }
            }
        }
        val needsFloor = loading != null || gesture != null ||
            placements.any { it.anchor == null || it.dragNeedsAnchor }
        if (tracking && needsFloor && now - lastFloorSample > 250_000_000L) {
            lastFloorSample = now
            floors = findFloors(session, frame)
        }
        val asset = uploading
        val product = loading
        if (asset != null && product != null) {
            // SceneView 2.3.0's ModelLoader.updateLoad() is a no-op.
            loader.resourceLoader.asyncUpdateLoad()
            if (loader.resourceLoader.asyncGetLoadProgress() >= 1f) {
                uploading = null
                val shared = SharedModel(asset)
                assets[product.model] = shared
                complete(product, shared)
            } else if (SystemClock.elapsedRealtime() - loadStarted > 30_000L) {
                loadFailed(product, IOException("Timed out uploading GLB resources"))
            }
        }
        placements.forEach { item ->
            try {
                if (gesture?.item === item) return@forEach
                when {
                    item.dragNeedsAnchor -> {
                        if (tracking && now >= item.nextAnchorAttempt) commitDrag(item, session)
                    }
                    item.surface == ArPlacementSurface.PREVIEW -> {
                        if (tracking && now >= item.nextAnchorAttempt) {
                            item.nextAnchorAttempt = now + 500_000_000L
                            resolvePreview(item, frame, session)
                        }
                        if (!item.positioned) showPreview(item)
                    }
                    tracking -> trackAnchor(item, now)
                }
            } catch (error: IllegalStateException) {
                if (!item.positioned) showPreview(item)
                Log.d("SanaaAR", "Placement waiting for tracking: " + item.id, error)
            }
        }
        updateSelection()
    }

    private fun findFloors(session: Session, frame: Frame): List<Plane> {
        val cameraY = frame.camera.pose.ty()
        val candidates = session.getAllTrackables(Plane::class.java).filter {
            it.type == Plane.Type.HORIZONTAL_UPWARD_FACING &&
                it.trackingState == TrackingState.TRACKING && it.subsumedBy == null &&
                it.extentX >= 0.65f && it.extentZ >= 0.65f &&
                cameraY - it.centerPose.ty() in 0.85f..3f
        }
        val known = floors.map { it.subsumedBy ?: it }.filter {
            it.trackingState == TrackingState.TRACKING && it.type == Plane.Type.HORIZONTAL_UPWARD_FACING
        }
        val all = (candidates + known).distinct()
        val lowest = all.minOfOrNull { it.centerPose.ty() } ?: return emptyList()
        return all.filter { it.centerPose.ty() - lowest < 0.10f }
    }

    private fun floorHit(frame: Frame, x: Float, y: Float): HitResult? =
        frame.hitTest(x, y).firstOrNull {
            val plane = it.trackable as? Plane
            plane != null && plane in floors && plane.isPoseInPolygon(it.hitPose)
        }

    private fun showPreview(item: Placed) {
        val point = projection.atDistance(item.screenX * scene.width, item.screenY * scene.height, item.distance) ?: return
        item.pivot.position = point
        item.pivot.isVisible = true
        item.positioned = true
    }

    private fun resolvePreview(item: Placed, frame: Frame, session: Session) {
        val x = item.screenX * scene.width
        val y = item.screenY * scene.height
        val floor = floorHit(frame, x, y)
        if (floor != null) {
            anchor(item, floor.createAnchor(), ArPlacementSurface.FLOOR)
            return
        }
        val instant = frame.hitTestInstantPlacement(x, y, item.distance).firstOrNull()
        val point = instant?.trackable as? InstantPlacementPoint
        if (point == null) {
            // Even without a hit, pin the estimate as soon as the camera tracks.
            val p = projection.atDistance(x, y, item.distance) ?: return
            anchor(item, session.createAnchor(Pose.makeTranslation(p.x, p.y, p.z)), ArPlacementSurface.WORLD)
            return
        }
        val surface = ArPlacementSurface.INSTANT.refineInstant(
            point.trackingMethod == InstantPlacementPoint.TrackingMethod.FULL_TRACKING,
        )
        anchor(item, checkNotNull(instant).createAnchor(), surface, point)
    }

    private fun anchor(item: Placed, next: Anchor, surface: ArPlacementSurface, point: InstantPlacementPoint? = null) {
        item.anchor?.detach()
        item.anchor = next
        item.instant = point
        item.surface = surface
        item.model.isShadowCaster = surface == ArPlacementSurface.FLOOR
        item.anchorState = null
        item.anchorCount++
        item.nextAnchorAttempt = 0L
        if (item.positioned) beginTransition(item, frameTime)
        else item.pivot.position = next.pose.position()
        item.positioned = true
        item.pivot.isVisible = true
        Log.i("SanaaAR", "id=${item.id} anchor=${item.anchorCount} surface=$surface method=${point?.trackingMethod}")
    }

    private fun beginTransition(item: Placed, now: Long) {
        item.transitionFrom = item.pivot.position
        item.transitionStart = now
    }

    private fun trackAnchor(item: Placed, now: Long) {
        val anchor = item.anchor ?: return
        val state = anchor.trackingState
        if (state != item.anchorState) {
            Log.i("SanaaAR", "id=${item.id} anchor=${item.anchorCount} ${item.anchorState} -> $state")
            if (item.anchorState == TrackingState.PAUSED) beginTransition(item, now)
            item.anchorState = state
        }
        if (state == TrackingState.STOPPED) {
            anchor.detach()
            item.anchor = null
            item.instant = null
            item.surface = ArPlacementSurface.WORLD
            item.dragNeedsAnchor = true
            return
        }
        if (state != TrackingState.TRACKING) return
        val refined = item.surface.refineInstant(
            item.instant?.trackingMethod == InstantPlacementPoint.TrackingMethod.FULL_TRACKING,
        )
        if (refined != item.surface) {
            item.surface = refined
            item.instant = null
            beginTransition(item, now)
            Log.i("SanaaAR", "id=${item.id} FULL_TRACKING")
        }
        // Ease the depth correction itself so apparent size changes continuously
        // while the model retains its exact metric scale. Never filter the camera.
        val target = anchor.pose.position()
        val from = item.transitionFrom
        val current = item.pivot.position
        if (from != null) {
            val t = placementProgress(now - item.transitionStart)
            item.pivot.position = from + (target - from) * t
            if (t >= 1f) item.transitionFrom = null
        } else {
            val delta = target - current
            if (placementMoved(delta.x, delta.y, delta.z)) item.pivot.position = target
        }
    }

    private fun floorUnder(point: Position): Pair<Plane, Pose>? = floors.firstNotNullOfOrNull { floor ->
        val pose = Pose.makeTranslation(point.x, floor.centerPose.ty(), point.z)
        if (floor.trackingState == TrackingState.TRACKING &&
            abs(point.y - pose.ty()) < 0.05f && floor.isPoseInPolygon(pose)) floor to pose else null
    }

    fun touch(event: MotionEvent, hit: Node?): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                val item = generateSequence(hit) { it.parent }.firstNotNullOfOrNull { node ->
                    placements.firstOrNull { it.model === node }
                }
                if (item != null) select(item)
                gesture = Gesture(item).apply { startPointer(event, 0) }
            }
            MotionEvent.ACTION_POINTER_DOWN -> gesture?.let {
                if (it.item != null && event.pointerCount == 2) {
                    it.twisting = true
                    it.angle = event.angle()
                    it.offset = null
                    it.dragHeight = null
                }
            }
            MotionEvent.ACTION_MOVE -> gesture?.let { edit ->
                val item = edit.item ?: return@let
                if (event.pointerCount == 2 && edit.twisting) {
                    val angle = event.angle()
                    edit.angle?.let { previous ->
                        item.angle = (item.angle - rotationDelta(previous, angle)) % 360f
                        item.pivot.rotation = Rotation(0f, item.angle, 0f)
                    }
                    edit.angle = angle
                } else if (event.pointerCount == 1) {
                    val i = event.findPointerIndex(edit.pointerId)
                    if (i >= 0) drag(edit, item, event.getX(i), event.getY(i))
                }
            }
            MotionEvent.ACTION_POINTER_UP -> gesture?.let {
                it.angle = null
                it.offset = null
                it.dragHeight = null
                if (event.pointerCount == 2) {
                    it.startPointer(event, if (event.actionIndex == 0) 1 else 0)
                } else if (event.pointerCount == 3 && it.twisting) {
                    val remaining = (0..2).filter { index -> index != event.actionIndex }
                    it.angle = event.angle(remaining[0], remaining[1])
                }
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                val edit = gesture
                gesture = null
                if (edit?.item != null && edit.dragging && edit.item.surface != ArPlacementSurface.PREVIEW) {
                    scene.session?.let { session -> commitDrag(edit.item, session) }
                } else if (edit?.item == null && event.actionMasked == MotionEvent.ACTION_UP && edit != null &&
                    abs(event.x - edit.startX) < touchSlop && abs(event.y - edit.startY) < touchSlop) {
                    select(null)
                }
            }
        }
        return true
    }

    private fun Gesture.startPointer(event: MotionEvent, index: Int) {
        pointerId = event.getPointerId(index)
        startX = event.getX(index)
        startY = event.getY(index)
    }

    private fun MotionEvent.angle(first: Int = 0, second: Int = 1) =
        touchAngle(getX(first), getY(first), getX(second), getY(second))

    private fun drag(edit: Gesture, item: Placed, x: Float, y: Float) {
        if (!edit.dragging && abs(x - edit.startX) + abs(y - edit.startY) < touchSlop) return
        if (item.surface == ArPlacementSurface.PREVIEW) {
            if (scene.width <= 0 || scene.height <= 0) return
            item.screenX = (item.screenX + (x - edit.startX) / scene.width).coerceIn(0.03f, 0.97f)
            item.screenY = (item.screenY + (y - edit.startY) / scene.height).coerceIn(0.10f, 0.95f)
            edit.startX = x
            edit.startY = y
            edit.dragging = true
            showPreview(item)
            return
        }
        if (scene.frame?.camera?.trackingState != TrackingState.TRACKING) return
        val current = item.pivot.position
        if (edit.offset == null) {
            edit.dragDistance = projection.distanceTo(current).coerceIn(0.2f, 10f)
            val initialFloor = projection.horizontal(edit.startX, edit.startY, current.y)
            val grab = initialFloor ?: projection.atDistance(edit.startX, edit.startY, edit.dragDistance) ?: return
            edit.dragHeight = current.y.takeIf { initialFloor != null }
            edit.offset = current - grab
        }
        val height = edit.dragHeight
        val intersection = if (height != null) projection.horizontal(x, y, height)
            else projection.atDistance(x, y, edit.dragDistance)
        if (intersection == null) return
        val offset = checkNotNull(edit.offset)
        val proposed = intersection + offset
        val floor = if (item.surface == ArPlacementSurface.FLOOR) floorUnder(proposed) else null
        item.pivot.position = Position(proposed.x, floor?.second?.ty() ?: current.y, proposed.z)
        edit.dragging = true
        item.transitionFrom = null
        item.dragNeedsAnchor = true
    }

    private fun commitDrag(item: Placed, session: Session) {
        if (scene.frame?.camera?.trackingState != TrackingState.TRACKING) return
        val position = item.pivot.position
        val floor = floorUnder(position)
        item.nextAnchorAttempt = frameTime + 500_000_000L
        try {
            val next = floor?.first?.createAnchor(floor.second)
                ?: session.createAnchor(Pose.makeTranslation(position.x, position.y, position.z))
            anchor(item, next, if (floor == null) ArPlacementSurface.WORLD else ArPlacementSurface.FLOOR)
            item.dragNeedsAnchor = false
        } catch (error: RuntimeException) {
            Log.d("SanaaAR", "Re-anchoring deferred: " + item.id, error)
        }
    }

    private fun select(item: Placed?) {
        selected = item
        onSelection(item?.product)
        updateSelection()
    }

    private fun updateSelection() {
        val item = selected
        val incomplete = if (item != null) item.surface.takeIf { it.isApproximate }
            else placements.firstOrNull { it.surface.isApproximate }?.surface
        onPlacementStatus(incomplete)
        if (item == null || !item.positioned) {
            onOutline(emptyList())
            return
        }
        val center = item.pivot.position + Position(0f, 0.008f, 0f)
        val angle = Math.toRadians(item.angle.toDouble())
        val c = kotlin.math.cos(angle).toFloat()
        val s = kotlin.math.sin(angle).toFloat()
        val x = item.footprintX + 0.025f
        val z = item.footprintZ + 0.025f
        val points = listOf(-x to -z, x to -z, x to z, -x to z).mapNotNull { (dx, dz) ->
            projection.project(center + Position(dx * c + dz * s, 0f, dz * c - dx * s))
        }
        onOutline(if (points.size == 4) points else emptyList())
    }

    fun deleteSelected() {
        val item = selected ?: return
        if (gesture?.item === item) gesture = null
        select(null)
        remove(item)
    }

    private fun remove(item: Placed) {
        item.anchor?.detach()
        item.model.parent = null
        scene.removeChildNode(item.pivot)
        item.pivot.destroy()
        item.shared.reusable.addLast(item.model)
        item.shared.inUse--
        placements.remove(item)
        logNodes("removed", item)
        releaseUnused(item.product.model, item.shared)
    }

    private fun releaseUnused(path: String, shared: SharedModel) {
        if (shared.inUse == 0 && assets.remove(path) != null) {
            shared.reusable.clear()
            loader.assetLoader.destroyAsset(shared.asset)
            Log.i("SanaaAR", "Released GLB " + path)
        }
    }

    fun close() {
        cancelLoad()
        gesture = null
        select(null)
        placements.toList().forEach(::remove)
    }

    private fun Pose.position() = Position(tx(), ty(), tz())
}
