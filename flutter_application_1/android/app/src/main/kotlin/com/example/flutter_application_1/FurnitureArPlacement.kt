package com.example.flutter_application_1

import android.content.Context
import android.os.SystemClock
import android.util.Log
import android.view.MotionEvent
import com.google.android.filament.gltfio.FilamentAsset
import io.github.sceneview.ar.node.AnchorNode
import com.google.ar.core.Frame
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
        val root: AnchorNode,
        val surface: ArPlacementSurface,
    ) {
        var angle = 0f
        var state: TrackingState? = null
    }

    private class Gesture(val item: Placed?) {
        var offset: Position? = null
        var angle: Float? = null
        var dragHeight: Float? = null
        var updates = 0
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
    private var closed = false
    private var pending: ArFurniture? = null
    private var lastAdd = 0L
    private var lastAddedId: String? = null
    private val loader = scene.modelLoader
    private val modelReadLock = Mutex()
    private val touchSlop = android.view.ViewConfiguration.get(scene.context).scaledTouchSlop

    private fun logNodes(action: String, item: Placed) {
        val count = placements.sumOf { it.pivot.childNodes.count { node -> node is ModelNode } }
        Log.i("SanaaAR", "$action id=${item.id} product=${item.product.id} " +
            "node=${System.identityHashCode(item.model)} anchors=${scene.childNodes.count { it is AnchorNode }} models=$count")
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
        if (closed) return
        val now = SystemClock.elapsedRealtime()
        if (loading?.id == product.id || (lastAddedId == product.id && now - lastAdd < 450L)) return
        if (placements.size >= 8) {
            onMessage("8 хүртэл тавилга байрлуулна.")
            return
        }
        cancelLoad()
        pending = product
        Log.i("SanaaAR", "pending=${product.id} tracking=$cameraTracking")
    }

    private fun startLoad(product: ArFurniture) {
        loading = product
        loadStarted = SystemClock.elapsedRealtime()
        onLoading(true)
        if (assets.containsKey(product.model)) return
        read = scope.launch {
            try {
                val data = withContext(Dispatchers.IO) {
                    modelReadLock.withLock { modelData(product.model) }
                }
                if (closed || loading != product) return@launch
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

    private fun Node.disableEditing() {
        isEditable = false
        isPositionEditable = false
        isRotationEditable = false
        isScaleEditable = false
        isSmoothTransformEnabled = false
    }

    private fun complete(product: ArFurniture, shared: SharedModel, session: Session, frame: Frame) {
        val pose = frame.camera.pose
        val z = pose.zAxis
        val target = placementTarget(Position(pose.tx(), pose.ty(), pose.tz()), Position(-z[0], -z[1], -z[2]))
            ?: return
        val floor = session.getAllTrackables(Plane::class.java).asSequence().filter {
            it.trackingState == TrackingState.TRACKING && it.subsumedBy == null &&
                it.type == Plane.Type.HORIZONTAL_UPWARD_FACING &&
                it.extentX >= 0.65f && it.extentZ >= 0.65f &&
                pose.ty() - it.centerPose.ty() in 0.85f..3f &&
                it.isPoseInPolygon(Pose.makeTranslation(target.x, it.centerPose.ty(), target.z))
        }.minOfOrNull { it.centerPose.ty() }
        val surface = if (floor == null) ArPlacementSurface.WORLD else ArPlacementSurface.FLOOR
        val world = Pose.makeTranslation(target.x, floor ?: target.y, target.z)
        val anchor = try {
            session.createAnchor(world)
        } catch (_: com.google.ar.core.exceptions.NotTrackingException) {
            return
        } catch (error: RuntimeException) {
            loadFailed(product, error)
            return
        }
        var root: AnchorNode? = null
        var pivot: Node? = null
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
            // The asset owns the GLB entities. Only the pivot scales the authored units.
            model.position = Position(-center.x, half.y - center.y, -center.z)
            model.disableEditing()
            model.isShadowCaster = floor != null
            root = AnchorNode(scene.engine, anchor)
            root.disableEditing()
            // Retain the last tracked pose across short IMU gaps.
            root.visibleTrackingStates = setOf(TrackingState.TRACKING, TrackingState.PAUSED)
            root.visibleCameraTrackingStates = root.visibleTrackingStates
            root.isTouchable = false
            pivot = Node(scene.engine)
            pivot.disableEditing()
            pivot.isTouchable = false
            pivot.scale = Scale(factor, factor, factor)
            pivot.addChildNode(model)
            root.addChildNode(pivot)
            scene.addChildNode(root)
            val item = Placed(nextId++, product, shared, pivot, model,
                corrected[0] / 2f, corrected[2] / 2f, root, surface)
            Log.i("SanaaAR", "created id=${item.id} anchor=$anchor surface=$surface pose=$world")
            shared.inUse++
            placements += item
            logNodes("added", item)
            lastAddedId = product.id
            lastAdd = SystemClock.elapsedRealtime()
            select(item)
            loading = null
            onLoading(false)
        } catch (error: Exception) {
            root?.let { scene.removeChildNode(it) }
            pivot?.clearChildNodes()
            pivot?.destroy()
            if (root == null) anchor.detach() else root.destroy()
            loadFailed(product, error)
        }
    }

    private fun loadFailed(product: ArFurniture, error: Exception) {
        Log.w("SanaaAR", "GLB load failed: " + product.id, error)
        cancelLoad()
        onMessage("3D загварыг ачаалж чадсангүй.")
    }

    private fun cancelLoad() {
        pending = null
        read?.cancel()
        read = null
        uploading?.let {
            loader.resourceLoader.asyncCancelLoad()
            loader.assetLoader.destroyAsset(it)
        }
        uploading = null
        loading?.model?.let { path -> assets[path]?.let { releaseUnused(path, it) } }
        loading = null
        onLoading(false)
    }

    fun pause() {
        cameraTracking = false
        finishGesture(cancel = true)
        onOutline(emptyList())
    }

    fun update(session: Session, frame: Frame) {
        val now = frame.timestamp
        if (closed || now == 0L || now == frameTime) return
        recordFrame(now)
        frameTime = now
        cameraTracking = frame.camera.trackingState == TrackingState.TRACKING
        if (cameraTracking) {
            projection.update(frame.camera, scene.width, scene.height)
            pending?.let {
                pending = null
                startLoad(it)
            }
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
            } else if (SystemClock.elapsedRealtime() - loadStarted > 30_000L) {
                loadFailed(product, IOException("Timed out uploading GLB resources"))
            }
        }
        // SceneView updates the root AnchorNodes before invoking this callback.
        // No existing furniture transform is written here during tracking.
        if (cameraTracking && product != null && loading === product) {
            assets[product.model]?.let { complete(product, it, session, frame) }
        }
        placements.forEach { item ->
            val state = item.root.anchor.trackingState
            if (item.state != state) {
                item.state = state
                Log.i("SanaaAR", "id=${item.id} tracking=$state")
            }
        }
        if (gesture?.item?.state == TrackingState.STOPPED) finishGesture(cancel = true)
        updateSelection()
    }

    fun touch(event: MotionEvent, hit: Node?): Boolean {
        if (closed) return true
        if (!cameraTracking || gesture?.item?.state == TrackingState.PAUSED) {
            when (event.actionMasked) {
                MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_UP -> finishGesture(cancel = true)
                MotionEvent.ACTION_MOVE -> gesture?.let {
                    it.offset = null
                    it.angle = null
                }
            }
            return true
        }
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                val item = generateSequence(hit) { it.parent }.firstNotNullOfOrNull { node ->
                    placements.firstOrNull { it.model === node && it.state == TrackingState.TRACKING }
                }
                if (item != null) {
                    select(item)
                    Log.d("SanaaAR", "touch id=${item.id}")
                }
                gesture = Gesture(item).apply { startPointer(event, 0) }
            }
            MotionEvent.ACTION_POINTER_DOWN -> gesture?.let {
                if (it.item != null && event.pointerCount == 2) {
                    Log.d("SanaaAR", "twist id=${it.item.id}")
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
                        edit.updates++
                        item.pivot.worldRotation = Rotation(0f, item.angle, 0f)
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
                finishGesture(cancel = event.actionMasked == MotionEvent.ACTION_CANCEL)
                if (edit?.item == null && event.actionMasked == MotionEvent.ACTION_UP && edit != null &&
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
        twisting = false
        item?.let {
            val base = it.pivot.worldPosition
            dragHeight = base.y
            offset = baseHit(startX, startY, base.y)?.let { hit -> base - hit }
        }
    }

    private fun MotionEvent.angle(first: Int = 0, second: Int = 1) =
        touchAngle(getX(first), getY(first), getX(second), getY(second))

    private fun baseHit(x: Float, y: Float, height: Float): Position? {
        val ray = scene.cameraNode.screenPointToRay(x, y)
        val p = ray.origin
        val d = ray.direction
        return intersectBase(Position(p.x, p.y, p.z), Position(d.x, d.y, d.z), height)
    }

    private fun drag(edit: Gesture, item: Placed, x: Float, y: Float) {
        if (!edit.dragging && abs(x - edit.startX) + abs(y - edit.startY) < touchSlop) return
        val height = edit.dragHeight ?: return
        val point = baseHit(x, y, height) ?: return
        val offset = edit.offset ?: run {
            edit.offset = item.pivot.worldPosition - point
            return
        }
        val target = point + offset
        item.pivot.worldPosition = Position(target.x, height, target.z)
        edit.dragging = true
        edit.updates++
    }

    private fun finishGesture(cancel: Boolean) {
        val edit = gesture ?: return
        gesture = null
        val item = edit.item ?: return
        Log.d("SanaaAR", "end id=${item.id} cancel=$cancel updates=${edit.updates} yaw=${item.angle}")
        if (!edit.dragging) return
        val pivot = item.pivot
        val old = item.root.anchor
        val session = scene.session
        if (cancel || !cameraTracking || session == null || old.trackingState != TrackingState.TRACKING) {
            pivot.position = Position(0f, 0f, 0f)
            return
        }
        val p = pivot.worldPosition
        val orientation = pivot.worldQuaternion
        val replacement = try {
            session.createAnchor(Pose.makeTranslation(p.x, p.y, p.z))
        } catch (error: RuntimeException) {
            pivot.position = Position(0f, 0f, 0f)
            Log.w("SanaaAR", "Drag rolled back id=${item.id}", error)
            return
        }
        // AnchorNode.anchor updates the root pose but leaves the old anchor attached.
        item.root.anchor = replacement
        pivot.position = Position(0f, 0f, 0f)
        pivot.worldQuaternion = orientation
        old.detach()
        Log.i("SanaaAR", "replaced anchor id=${item.id} position=$p old detached")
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
        if (item == null || !cameraTracking || item.state != TrackingState.TRACKING) {
            onOutline(emptyList())
            return
        }
        val center = item.pivot.worldPosition + Position(0f, 0.008f, 0f)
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
        scene.removeChildNode(item.root)
        item.model.parent = null
        item.pivot.destroy()
        item.root.destroy() // AnchorNode owns and detaches its current anchor.
        item.shared.reusable.addLast(item.model)
        item.shared.inUse--
        placements.remove(item)
        logNodes("removed", item)
        if (loading?.model != item.product.model) releaseUnused(item.product.model, item.shared)
    }

    private fun releaseUnused(path: String, shared: SharedModel) {
        if (shared.inUse == 0 && assets.remove(path) != null) {
            shared.reusable.clear()
            loader.assetLoader.destroyAsset(shared.asset)
            Log.i("SanaaAR", "Released GLB " + path)
        }
    }

    fun close() {
        if (closed) return
        closed = true
        cancelLoad()
        gesture = null
        select(null)
        placements.toList().forEach(::remove)
        Log.i("SanaaAR", "closed models=${placements.size} assets=${assets.size}")
    }
}
