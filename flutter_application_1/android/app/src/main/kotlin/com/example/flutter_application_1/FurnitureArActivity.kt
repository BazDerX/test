package com.example.flutter_application_1

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.Spinner
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleRegistry
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.HitResult
import com.google.ar.core.Plane
import com.google.ar.core.Pose
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.CameraNotAvailableException
import com.google.ar.core.exceptions.UnavailableArcoreNotInstalledException
import com.google.ar.core.exceptions.UnavailableDeviceNotCompatibleException
import com.google.ar.core.exceptions.UnavailableSdkTooOldException
import com.google.ar.core.exceptions.UnavailableUserDeclinedInstallationException
import io.flutter.FlutterInjector
import io.github.sceneview.ar.ARSceneView
import io.github.sceneview.ar.node.AnchorNode
import io.github.sceneview.gesture.GestureDetector
import io.github.sceneview.math.Position
import io.github.sceneview.math.Rotation
import io.github.sceneview.math.Scale
import io.github.sceneview.node.ModelNode
import io.github.sceneview.node.Node
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

class FurnitureArActivity : ComponentActivity() {
    private data class Furniture(val assetPath: String, val label: String, val productId: String?,
        val widthM: Float?, val depthM: Float?, val heightM: Float?)

    private class Placement(
        val furniture: Furniture,
        val anchor: AnchorNode,
        val transform: Node,
        val model: ModelNode,
        val number: Int,
        var scale: Float = 1f,
        var angle: Float = 0f,
    )

    private val placements = mutableListOf<Placement>()
    private var nextNumber = 1
    private var catalogModels = emptyList<Furniture>()
    private lateinit var furniture: Furniture
    private var selected: Placement? = null
    private var pendingAnchor: AnchorNode? = null
    private var modelJob: Job? = null
    private var moving = false
    private var scene: ARSceneView? = null
    private var arLighting: FurnitureArLighting? = null
    private var sceneLifecycle: LifecycleRegistry? = null
    private var resumed = false
    private var checking = false
    private var installRequested = false
    private var permissionRequested = false
    private var permissionDenied = false
    private var depthOcclusionConfigured = false
    private var diagnosticStart = 0L
    private var diagnosticFrames = 0
    private var trackStatus = ""
    private var notice: String? = null
    private var rebuildingSelection = false
    private lateinit var viewport: FrameLayout
    private lateinit var status: TextView
    private lateinit var retry: Button
    private lateinit var catalog: Spinner
    private lateinit var objects: Spinner
    private lateinit var move: Button
    private lateinit var editButtons: List<Button>

    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        permissionRequested = false
        permissionDenied = !granted
        if (granted) {
            prepare()
        } else {
            showStartup("AR ашиглахын тулд камерын зөвшөөрөл хэрэгтэй.", "Камерын зөвшөөрөл")
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val names = intent.getStringArrayListExtra("model_names") ?: arrayListOf<String>()
        val paths = intent.getStringArrayListExtra("model_paths") ?: arrayListOf<String>()
        if (names.isEmpty() || names.size != paths.size) {
            Log.w("SanaaAR", "AR opened without a valid model catalog")
            finish()
            return
        }
        val ids = intent.getStringArrayListExtra("model_ids")
        val widths = intent.getFloatArrayExtra("model_widths_m")
        val depths = intent.getFloatArrayExtra("model_depths_m")
        val heights = intent.getFloatArrayExtra("model_heights_m")
        fun valid(values: FloatArray?, index: Int): Float? =
            values?.getOrNull(index)?.takeIf { it.isFinite() && it > 0f }
        catalogModels = names.indices.map { i ->
            Furniture(paths[i], names[i], ids?.getOrNull(i)?.ifEmpty { null },
                valid(widths, i), valid(depths, i), valid(heights, i))
        }
        furniture = catalogModels.first()
        installRequested = savedInstanceState?.getBoolean("ar_install_requested") == true
        createLayout()
        showStartup("ARCore дэмжлэгийг шалгаж байна…")
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putBoolean("ar_install_requested", installRequested)
        super.onSaveInstanceState(outState)
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        if (scene != null) {
            changeSceneState(Lifecycle.State.RESUMED)
        } else if (!permissionDenied ||
            checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        ) {
            prepare()
        }
    }

    override fun onPause() {
        resumed = false
        changeSceneState(Lifecycle.State.STARTED)
        super.onPause()
    }

    private fun changeSceneState(state: Lifecycle.State) {
        try {
            sceneLifecycle?.currentState = state
        } catch (error: Exception) {
            closeScene()
            startupFailure(error)
        }
    }

    private fun prepare() {
        if (!resumed || isFinishing || isDestroyed || scene != null || checking || permissionRequested) return
        checking = true
        showStartup("ARCore дэмжлэгийг шалгаж байна…")
        try {
            ArCoreApk.getInstance().checkAvailabilityAsync(this) { availability ->
                checking = false
                if (!resumed || isFinishing || isDestroyed) return@checkAvailabilityAsync
                when {
                    availability.isUnsupported ->
                        showStartup("Энэ төхөөрөмж ARCore дэмждэггүй. ARCore дэмждэг Android утас шаардлагатай.")
                    !availability.isSupported ->
                        showStartup("ARCore дэмжлэгийг баталгаажуулж чадсангүй.", "Дахин шалгах")
                    else -> installAndOpen()
                }
            }
        } catch (error: Exception) {
            checking = false
            startupFailure(error)
        }
    }

    private fun installAndOpen() {
        try {
            when (ArCoreApk.getInstance().requestInstall(this, !installRequested)) {
                ArCoreApk.InstallStatus.INSTALL_REQUESTED -> {
                    installRequested = true
                    showStartup("Google Play Services for AR суулгаж байна…")
                    return
                }
                ArCoreApk.InstallStatus.INSTALLED -> Unit
            }
            if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                permissionRequested = true
                showStartup("Камерын зөвшөөрөл хүлээж байна…")
                permission.launch(Manifest.permission.CAMERA)
                return
            }
            val cameras = getSystemService(CameraManager::class.java)
            if (cameras == null || cameras.cameraIdList.none { id ->
                    cameras.getCameraCharacteristics(id).get(CameraCharacteristics.LENS_FACING) ==
                        CameraCharacteristics.LENS_FACING_BACK
                }
            ) {
                showStartup("AR ашиглах арын камер олдсонгүй.", "Дахин шалгах")
                return
            }
            openScene()
        } catch (error: Exception) {
            permissionRequested = false
            closeScene()
            startupFailure(error)
        }
    }

    private fun startupFailure(error: Exception) {
        Log.w("SanaaAR", "Could not start AR", error)
        when (error) {
            is UnavailableDeviceNotCompatibleException ->
                showStartup("Энэ төхөөрөмж ARCore дэмждэггүй. ARCore дэмждэг Android утас шаардлагатай.")
            is UnavailableUserDeclinedInstallationException, is UnavailableArcoreNotInstalledException -> {
                installRequested = false
                showStartup("Google Play Services for AR суулгах эсвэл шинэчлэх шаардлагатай.", "Дахин шалгах")
            }
            is UnavailableSdkTooOldException ->
                showStartup("SANAA-ийн шинэ хувилбар шаардлагатай.")
            is CameraNotAvailableException, is CameraAccessException ->
                showStartup("Камерт холбогдож чадсангүй. Камер ашиглаж буй бусад аппыг хаана уу.", "Дахин шалгах")
            else -> showStartup("AR эхлүүлж чадсангүй. Google Play Services for AR болон камерын тохиргоог шалгана уу.", "Дахин шалгах")
        }
    }

    private fun openScene() {
        showStartup("AR камер ачаалж байна…")
        trackStatus = ""
        notice = null
        val view = object : ARSceneView(
            context = this@FurnitureArActivity,
            sharedActivity = this@FurnitureArActivity,
            sessionConfiguration = { session, config ->
                config.focusMode = Config.FocusMode.AUTO
                config.planeFindingMode = Config.PlaneFindingMode.HORIZONTAL
                config.instantPlacementMode = Config.InstantPlacementMode.DISABLED
                config.lightEstimationMode = Config.LightEstimationMode.ENVIRONMENTAL_HDR
                val depthSupported = session.isDepthModeSupported(Config.DepthMode.AUTOMATIC)
                config.depthMode = if (depthSupported) Config.DepthMode.AUTOMATIC else Config.DepthMode.DISABLED
            },
            onSessionFailed = ::handleSceneFailure,
            onSessionUpdated = ::updateTracking,
            onGestureListener = object : GestureDetector.SimpleOnGestureListener() {
                override fun onSingleTapConfirmed(e: MotionEvent, node: Node?) {
                    handleTap(e.x, e.y, node)
                }
            },
        ) {
            override fun onFrame(frameTimeNanos: Long) {
                try {
                    super.onFrame(frameTimeNanos)
                } catch (error: Exception) {
                    handleSceneFailure(error)
                }
            }
        }
        scene = view
        view.arCore.checkAvailability = false
        view.arCore.checkCameraPermission = false
        // The pinned SceneView 2.3.0 includes a transparent shadow-only plane material.
        view.view.setShadowingEnabled(true)
        view.planeRenderer.isEnabled = true
        view.planeRenderer.isVisible = false
        view.planeRenderer.isShadowReceiver = true
        arLighting = FurnitureArLighting(view)
        val registry = LifecycleRegistry(this)
        sceneLifecycle = registry
        // Attach with our registry so SceneView does not register with the activity twice.
        view.lifecycle = registry
        viewport.addView(view, FrameLayout.LayoutParams(-1, -1))
        changeSceneState(Lifecycle.State.RESUMED)
        updateControls()
    }

    private fun handleSceneFailure(error: Exception) {
        val failedScene = scene ?: return
        viewport.post {
            if (scene === failedScene && !isDestroyed) {
                closeScene()
                startupFailure(error)
            }
        }
    }

    private fun Plane.isFloorCandidate(cameraY: Float) =
        type == Plane.Type.HORIZONTAL_UPWARD_FACING &&
            trackingState == TrackingState.TRACKING && subsumedBy == null &&
            centerPose.ty() < cameraY - 0.35f

    private fun updateTracking(session: Session, frame: Frame) {
        // Configure the camera stream after the scene exists and the session has
        // applied its actual depth mode. Unsupported devices keep normal rendering.
        if (!depthOcclusionConfigured) {
            scene?.cameraStream?.let { stream ->
                val enabled = session.config.depthMode == Config.DepthMode.AUTOMATIC
                stream.isDepthOcclusionEnabled = enabled
                depthOcclusionConfigured = true
                Log.i("SanaaAR", "Depth occlusion configured: $enabled")
            }
        }
        arLighting?.update(frame)
        val now = android.os.SystemClock.elapsedRealtime()
        if (diagnosticStart == 0L) diagnosticStart = now
        diagnosticFrames++
        if (now - diagnosticStart >= 10_000L) {
            val fps = diagnosticFrames * 1000f / (now - diagnosticStart)
            val heap = Runtime.getRuntime()
            val usedMb = (heap.totalMemory() - heap.freeMemory()) / (1024 * 1024)
            Log.i("SanaaAR", "FrameCallbacks/s=%.1f objects=%d JavaHeapMiB=%d nativeHeapMiB=%d".format(
                fps, placements.size, usedMb, android.os.Debug.getNativeHeapAllocatedSize() / (1024 * 1024)))
            diagnosticStart = now
            diagnosticFrames = 0
        }
        val camera = frame.camera
        val tracking = camera.trackingState == TrackingState.TRACKING
        val floor = tracking && session.getAllTrackables(Plane::class.java).any {
            it.isFloorCandidate(camera.pose.ty())
        }
        val newStatus = when {
            !tracking -> when (camera.trackingFailureReason) {
                TrackingFailureReason.INSUFFICIENT_LIGHT -> "Гэрэл бага байна. Өрөөг гэрэлтүүлнэ үү."
                TrackingFailureReason.EXCESSIVE_MOTION -> "Утсаа удаан хөдөлгөнө үү."
                TrackingFailureReason.INSUFFICIENT_FEATURES -> "Шалны хээтэй эсвэл ялгаралттай хэсэг рүү камераа чиглүүлнэ үү."
                else -> "Камер орчныг таньж байна…"
            }
            !floor -> "Шал илрүүлэхээр утсаа доош чиглүүлж, удаан хөдөлгөнө үү."
            moving -> "Тавилгыг зөөх газраа шалан дээр дарна уу."
            else -> "✓ Хэвтээ гадаргуу илэрлээ. Шалан дээр дарж тавилга байрлуулна уу."
        }
        if (trackStatus != newStatus) {
            trackStatus = newStatus
            refreshStatus()
        }
    }

    private fun handleTap(x: Float, y: Float, hitNode: Node?) {
        val view = scene ?: return
        if (pendingAnchor != null) return
        if (!moving) {
            val hierarchy = generateSequence(hitNode) { it.parent }.toSet()
            val item = placements.firstOrNull { it.model in hierarchy }
            if (item != null) {
                select(item)
                return
            }
        }
        val frame = view.frame ?: return
        if (frame.camera.trackingState != TrackingState.TRACKING) return
        try {
            val cameraY = frame.camera.pose.ty()
            val hit = frame.hitTest(x, y).firstOrNull {
                val plane = it.trackable as? Plane
                plane != null && plane.isFloorCandidate(cameraY) && plane.isPoseInPolygon(it.hitPose)
            }
            if (hit == null) {
                showNotice("Илэрсэн шалны хэсэг дээр дарна уу.")
            } else if (moving) {
                selected?.let { item ->
                    val previous = item.anchor.anchor
                    item.anchor.anchor = floorAnchor(hit)
                    previous.detach()
                    select(item)
                }
            } else {
                if (placements.size >= 8) {
                    showNotice("8 хүртэл тавилга байрлуулна. Нэмж байрлуулахын тулд нэгийг хасна уу.")
                } else {
                    place(view, hit)
                }
            }
        } catch (error: Exception) {
            Log.w("SanaaAR", "Floor hit or anchor failed", error)
            showNotice("Шал дээр байрлуулж чадсангүй. Камераа тогтоогоод дахин дарна уу.")
        }
    }

    // Use a consistent world-aligned basis so moving preserves the user's yaw.
    private fun floorAnchor(hit: HitResult) = hit.trackable.createAnchor(
        Pose.makeTranslation(hit.hitPose.tx(), hit.hitPose.ty(), hit.hitPose.tz()),
    )

    private fun place(view: ARSceneView, hit: HitResult) {
        val choice = furniture
        val anchor = AnchorNode(view.engine, floorAnchor(hit)).apply {
            isPositionEditable = false
            isTouchable = false
        }
        view.addChildNode(anchor)
        pendingAnchor = anchor
        showNotice("${choice.label} 3D загварыг ачаалж байна…")
        val loadStarted = android.os.SystemClock.elapsedRealtime()
        modelJob = lifecycleScope.launch {
            var model: ModelNode? = null
            var transform: Node? = null
            var asset: com.google.android.filament.gltfio.FilamentAsset? = null
            try {
                val assetPath = FlutterInjector.instance().flutterLoader()
                    .getLookupKeyForAsset(choice.assetPath)
                val instance = requireNotNull(view.modelLoader.loadModelInstance(assetPath))
                asset = instance.asset
                val node = ModelNode(instance, autoAnimate = false).apply {
                    isShadowCaster = true
                    // Authored +Y is up. Translate to the footprint center and ground the bounds.
                    position = Position(-center.x, halfExtent.y - center.y, -center.z)
                }
                model = node
                Log.i("SanaaAR", "Loaded ${choice.assetPath} product=${choice.productId ?: "unknown"} in ${android.os.SystemClock.elapsedRealtime() - loadStarted}ms; bounds(m)=${node.extents}")
                val expected = listOf(choice.widthM, choice.heightM, choice.depthM)
                val actual = listOf(node.extents.x, node.extents.y, node.extents.z)
                expected.forEachIndexed { index, size ->
                    if (size != null && kotlin.math.abs(actual[index] - size) > kotlin.math.max(0.02f, size * 0.05f)) {
                        Log.w("SanaaAR", "Model dimension mismatch axis=$index expected=${size}m actual=${actual[index]}m; authored scale retained")
                    }
                }
                val pivot = Node(view.engine).apply { isTouchable = false }
                transform = pivot
                anchor.addChildNode(pivot)
                pivot.addChildNode(node)
                val item = Placement(choice, anchor, pivot, node, nextNumber++)
                placements += item
                pendingAnchor = null
                select(item)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                Log.w("SanaaAR", "Could not load furniture", error)
                showNotice("3D загварыг ачаалж чадсангүй. Өөр загвар сонгоод дахин оролдоно уу.")
            } finally {
                if (pendingAnchor == anchor && scene == view) {
                    model?.parent = null
                    asset?.let(view.modelLoader::destroyModel)
                    transform?.destroy()
                    view.removeChildNode(anchor)
                    anchor.destroy()
                    pendingAnchor = null
                }
                if (scene == view) updateControls()
            }
        }
        updateControls()
    }

    private fun select(item: Placement?) {
        selected = item
        moving = false
        showNotice(item?.let { "${it.furniture.label} ${it.number} · ${(it.scale * 100).roundToInt()}%" })
        updateControls()
    }

    private fun remove(item: Placement) {
        val view = scene ?: return
        item.model.parent = null
        view.modelLoader.destroyModel(item.model.model)
        item.transform.destroy()
        view.removeChildNode(item.anchor)
        item.anchor.destroy()
        placements.remove(item)
    }

    private fun closeScene() {
        val view = scene ?: return
        modelJob?.cancel()
        pendingAnchor?.let {
            view.removeChildNode(it)
            it.destroy()
        }
        pendingAnchor = null
        placements.toList().forEach(::remove)
        selected = null
        moving = false
        arLighting?.destroy()
        arLighting = null
        scene = null
        depthOcclusionConfigured = false
        diagnosticStart = 0L
        diagnosticFrames = 0
        sceneLifecycle = null
        view.lifecycle = null
        viewport.removeView(view)
        view.destroy()
        updateControls()
    }

    override fun onDestroy() {
        closeScene()
        super.onDestroy()
    }

    private fun showStartup(message: String, action: String? = null) {
        status.text = message
        retry.visibility = if (action == null) View.GONE else View.VISIBLE
        retry.text = action
    }

    private fun showNotice(message: String?) {
        notice = message
        refreshStatus()
    }

    private fun refreshStatus() {
        val message = listOfNotNull(trackStatus.takeIf { it.isNotEmpty() }, notice).joinToString("\n")
        if (status.text != message) status.text = message
    }

    private fun createLayout() {
        val green = Color.rgb(43, 83, 67)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.rgb(248, 246, 240))
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        val header = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        header.addView(button("Буцах") { finish() })
        header.addView(TextView(this).apply {
            text = "AR — Тавилга байрлуулах"
            textSize = 18f
            setTextColor(green)
        })
        root.addView(header)
        viewport = FrameLayout(this).apply { setBackgroundColor(Color.rgb(27, 35, 31)) }
        root.addView(viewport, LinearLayout.LayoutParams(-1, 0, 1f))
        status = TextView(this).apply {
            setPadding(dp(12), dp(6), dp(12), dp(6))
            setTextColor(green)
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        root.addView(status)
        retry = button("Дахин шалгах") {
            if (retry.text == "Камерын зөвшөөрөл" &&
                !shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)
            ) {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
            } else {
                permissionDenied = false
                prepare()
            }
        }
        root.addView(retry)

        catalog = spinner("Нэмэх загвар")
        catalog.adapter = adapter(catalogModels.map { it.label })
        catalog.onItemSelectedListener = onSelection {
            val choice = catalogModels[it]
            if (choice != furniture) {
                furniture = choice
                moving = false
                showNotice("Нэмэх загвар · ${furniture.label}")
                updateControls()
            }
        }
        objects = spinner("Байршуулсан тавилга")
        objects.onItemSelectedListener = onSelection { index ->
            val item = placements.getOrNull(index - 1)
            if (!rebuildingSelection && item != selected) select(item)
        }
        root.addView(labeledSpinner("Нэмэх загвар", catalog))
        root.addView(labeledSpinner("Сонгосон тавилга", objects))

        move = button("Зөөх") {
            moving = !moving
            showNotice(if (moving) "Шалан дээр шинэ байрлалыг дарна уу." else null)
            updateControls()
        }
        editButtons = listOf(
            move,
            button("↶ 15°") { rotate(-15f) }.apply { contentDescription = "Зүүн тийш 15 градус эргүүлэх" },
            button("↷ 15°") { rotate(15f) }.apply { contentDescription = "Баруун тийш 15 градус эргүүлэх" },
            button("−") { resize(-0.1f) }.apply { contentDescription = "Тавилгыг жижигрүүлэх" },
            button("+") { resize(0.1f) }.apply { contentDescription = "Тавилгыг томруулах" },
            button("100%") {
                selected?.let {
                    it.scale = 1f
                    it.transform.scale = Scale(1f, 1f, 1f)
                    showNotice("${placementLabel(it)} · 100%")
                }
            }.apply { contentDescription = "Загварын анхны хэмжээг сэргээх" },
            button("Хасах") {
                selected?.let(::remove)
                select(null)
            },
        )
        root.addView(HorizontalScrollView(this).apply {
            addView(LinearLayout(this@FurnitureArActivity).apply {
                editButtons.forEach { addView(it) }
            })
        })
        setContentView(root)
        updateControls()
    }

    private fun updateControls() {
        catalog.isEnabled = scene != null && pendingAnchor == null
        objects.isEnabled = placements.isNotEmpty() && pendingAnchor == null
        if (objects.adapter?.count != placements.size + 1 ||
            placements.indices.any { index ->
                objects.adapter.getItem(index + 1) != placementLabel(placements[index])
            }
        ) {
            rebuildingSelection = true
            objects.adapter = adapter(listOf("Сонгоогүй") + placements.map(::placementLabel))
            rebuildingSelection = false
        }
        val position = placements.indexOf(selected) + 1
        if (objects.selectedItemPosition != position) objects.setSelection(position)
        editButtons.forEach { it.isEnabled = selected != null && pendingAnchor == null }
        move.text = if (moving) "Зөөхийг болих" else "Зөөх"
    }

    private fun placementLabel(item: Placement) = "${item.furniture.label} ${item.number}"

    private fun rotate(delta: Float) {
        selected?.let {
            it.angle = (it.angle + delta) % 360f
            it.transform.rotation = Rotation(0f, it.angle, 0f)
            showNotice("${placementLabel(it)} · ${it.angle.toInt()}°")
        }
    }

    private fun resize(delta: Float) {
        selected?.let {
            it.scale = (it.scale + delta).coerceIn(0.5f, 1.5f)
            it.transform.scale = Scale(it.scale, it.scale, it.scale)
            showNotice("${placementLabel(it)} · ${(it.scale * 100).roundToInt()}%")
        }
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

    private fun button(label: String, action: () -> Unit) =
        Button(this).apply {
            text = label
            isAllCaps = false
            minimumWidth = dp(44)
            setOnClickListener { action() }
        }

    private fun spinner(label: String) = Spinner(this).apply { contentDescription = label }

    private fun labeledSpinner(label: String, spinner: Spinner) = LinearLayout(this).apply {
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(12), 0, dp(12), 0)
        addView(TextView(this@FurnitureArActivity).apply { text = label })
        addView(spinner, LinearLayout.LayoutParams(0, dp(44), 1f))
    }

    private fun adapter(values: List<String>) =
        ArrayAdapter(this, android.R.layout.simple_spinner_item, values).apply {
            setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item)
        }

    private fun onSelection(action: (Int) -> Unit) = object : AdapterView.OnItemSelectedListener {
        override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) =
            action(position)
        override fun onNothingSelected(parent: AdapterView<*>?) = Unit
    }
}
