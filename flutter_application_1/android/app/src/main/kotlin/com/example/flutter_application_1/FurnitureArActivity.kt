package com.example.flutter_application_1

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.drawable.GradientDrawable
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.PixelCopy
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.lifecycleScope
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.CameraNotAvailableException
import com.google.ar.core.exceptions.UnavailableArcoreNotInstalledException
import com.google.ar.core.exceptions.UnavailableDeviceNotCompatibleException
import com.google.ar.core.exceptions.UnavailableSdkTooOldException
import com.google.ar.core.exceptions.UnavailableUserDeclinedInstallationException
import io.github.sceneview.ar.ARSceneView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

class FurnitureArActivity : ComponentActivity() {
    private var scene: ARSceneView? = null
    private var lighting: FurnitureArLighting? = null
    private var placement: FurnitureArPlacement? = null
    private var sceneLifecycle: LifecycleRegistry? = null
    private var resumed = false
    private var checking = false
    private var installRequested = false
    private var permissionRequested = false
    private var permissionDenied = false
    private var depthConfigured = false
    private var captureInProgress = false
    private var firstFrame = false
    private var trackingLostAt = 0L
    private var messageUntil = 0L
    private var selection: ArFurniture? = null
    private var placementStatus: ArPlacementSurface? = null
    private var pendingProduct: ArFurniture? = null
    private var lastTracking: TrackingState? = null
    private var outline = emptyList<Pair<Float, Float>>()
    private lateinit var viewport: FrameLayout
    private lateinit var status: TextView
    private lateinit var retry: TextView
    private lateinit var picker: FurnitureArPicker
    private lateinit var capture: View
    private lateinit var delete: View
    private lateinit var spinner: ProgressBar
    private lateinit var detail: TextView
    private lateinit var selectionOutline: View

    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        permissionRequested = false
        permissionDenied = !granted
        if (granted) prepare()
        else showStartup("AR ашиглахын тулд камерын зөвшөөрөл хэрэгтэй.", "Камерын зөвшөөрөл")
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        installRequested = savedInstanceState?.getBoolean("ar_install_requested") == true
        createLayout()
        showStartup("ARCore дэмжлэгийг шалгаж байна…")
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (!picker.collapse()) finish()
            }
        })
        val catalog = readCatalog()
        if (catalog.isEmpty()) {
            showStartup("AR-д ашиглах 3D загвар олдсонгүй.")
            Log.w("SanaaAR", "Missing catalog transport")
            return
        }
        lifecycleScope.launch {
            val models = withContext(Dispatchers.IO) {
                catalog.filter { validFurnitureModel(this@FurnitureArActivity, it) }
            }
            Log.i("SanaaAR", "AR catalog validated: " + models.size + "/" + catalog.size)
            val initialId = intent.getStringExtra("initial_product_id")
            if (initialId == null) {
                picker.bind(models)
                return@launch
            }
            val initial = models.singleOrNull { it.id == initialId }
            if (initial == null) {
                android.widget.Toast.makeText(this@FurnitureArActivity,
                    "Энэ тавилгын AR загварыг ачаалах боломжгүй байна.", android.widget.Toast.LENGTH_LONG).show()
                finish()
                return@launch
            }
            // Keep the selected card visible even when it was last in the catalog.
            picker.bind(listOf(initial) + models.filterNot { it.id == initialId })
            picker.mark(initialId)
            queueProduct(initial)
        }
    }

    private fun readCatalog(): List<ArFurniture> {
        val names = intent.getStringArrayListExtra("model_names").orEmpty()
        val paths = intent.getStringArrayListExtra("model_paths").orEmpty()
        val ids = intent.getStringArrayListExtra("model_ids").orEmpty()
        val thumbnails = intent.getStringArrayListExtra("model_thumbnails").orEmpty()
        val categories = intent.getStringArrayListExtra("model_categories").orEmpty()
        val quality = intent.getStringArrayListExtra("model_dimension_quality").orEmpty()
        val dimensions = listOf("model_widths_m", "model_heights_m", "model_depths_m")
            .map(intent::getFloatArrayExtra)
        if (listOf(paths, ids, thumbnails, categories, quality).any { it.size != names.size }) return emptyList()
        return names.indices.map { i ->
            ArFurniture(ids[i], names[i], paths[i], thumbnails[i], categories[i], quality[i],
                FloatArray(3) { axis -> dimensions[axis]?.getOrNull(i) ?: Float.NaN })
        }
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
        placement?.pause()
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
        showStartup("Камер асаж байна…")
        firstFrame = false
        lastTracking = null
        val view = object : ARSceneView(
            context = this@FurnitureArActivity,
            sharedActivity = this@FurnitureArActivity,
            sessionConfiguration = { _, config ->
                config.focusMode = Config.FocusMode.AUTO
                config.planeFindingMode = Config.PlaneFindingMode.HORIZONTAL
                config.lightEstimationMode = Config.LightEstimationMode.ENVIRONMENTAL_HDR
                config.depthMode = Config.DepthMode.DISABLED
            },
            onSessionFailed = ::handleSceneFailure,
            onSessionUpdated = ::updateTracking,
            onTouchEvent = { event, hit -> placement?.touch(event, hit?.node) ?: true },
        ) {
            override fun destroy() {
                // SceneView can destroy itself on window detach before Activity.onDestroy.
                if (this@FurnitureArActivity.scene === this) releaseSceneResources(this)
                super.destroy()
            }

            private var geometry: Triple<Int, Int, Int>? = null
            private var sampleStart = 0L
            private var renderFrames = 0
            private var maxFrameWork = 0L
            override fun onFrame(frameTimeNanos: Long) {
                val started = System.nanoTime()
                try {
                    val activeSession = session
                    val rotation = display?.rotation
                    if (activeSession != null && rotation != null && width > 0 && height > 0) {
                        val actual = Triple(rotation, width, height)
                        if (actual != geometry) {
                            activeSession.setDisplayGeometry(rotation, width, height)
                            geometry = actual
                            Log.i("SanaaAR", "Display geometry rotation=" + rotation + " viewport=" + width + "x" + height)
                        }
                    } else geometry = null
                    super.onFrame(frameTimeNanos)
                    if (sampleStart == 0L) sampleStart = started
                    renderFrames++
                    maxFrameWork = maxOf(maxFrameWork, System.nanoTime() - started)
                    val elapsed = started - sampleStart
                    if (elapsed >= 5_000_000_000L) {
                        Log.d("SanaaAR", "renderCallbacksPerSec=${(renderFrames - 1) * 1_000_000_000L / elapsed} " +
                            "maxFrameWorkMs=${maxFrameWork / 1_000_000L}")
                        sampleStart = 0L
                        renderFrames = 0
                        maxFrameWork = 0L
                    }
                } catch (error: Exception) {
                    handleSceneFailure(error)
                }
            }
        }
        scene = view
        givePlaneRendererMaterialOwnership(view)
        view.arCore.checkAvailability = false
        view.arCore.checkCameraPermission = false
        view.view.setShadowingEnabled(true)
        view.planeRenderer.isEnabled = true
        view.planeRenderer.isVisible = false
        view.planeRenderer.isShadowReceiver = true
        lighting = FurnitureArLighting(view)
        placement = FurnitureArPlacement(
            view, lifecycleScope,
            onSelection = {
                selection = it
                picker.mark(it?.id)
                delete.visibility = if (it != null) View.VISIBLE else View.GONE
                updateDetail()
            },
            onLoading = { spinner.visibility = if (it) View.VISIBLE else View.GONE },
            onMessage = ::message,
            onPlacementStatus = { value ->
                if (placementStatus != value) {
                    placementStatus = value
                    updateDetail()
                }
            },
            onOutline = { points ->
                if (outline.isNotEmpty() || points.isNotEmpty()) {
                    outline = points
                    selectionOutline.invalidate()
                }
            },
        )
        sceneLifecycle = LifecycleRegistry(this).also { view.lifecycle = it }
        viewport.addView(view, 0, FrameLayout.LayoutParams(-1, -1))
        changeSceneState(Lifecycle.State.RESUMED)
        placement?.let { editor ->
            pendingProduct?.let(editor::add)
            pendingProduct = null
        }
    }

    // SceneView 2.3.0 PlaneRenderer creates these through MaterialLoader, then
    // destroys them directly. The loader has no public unregister-only API.
    // Remove only those exact references before either owner can destroy them.
    private fun givePlaneRendererMaterialOwnership(view: ARSceneView) {
        val renderer = view.planeRenderer
        val loader = view.materialLoader
        try {
            val shadow = io.github.sceneview.ar.scene.PlaneRenderer::class.java
                .getDeclaredField("shadowMaterial").apply { isAccessible = true }.get(renderer)
            val materials = io.github.sceneview.loaders.MaterialLoader::class.java
                .getDeclaredField("materials").apply { isAccessible = true }.get(loader) as MutableList<*>
            val before = materials.size
            materials.removeAll { it === renderer.planeMaterial || it === shadow }
            Log.i("SanaaAR", "PlaneRenderer owns ${before - materials.size} materials")
        } catch (error: ReflectiveOperationException) {
            Log.e("SanaaAR", "Check SceneView material ownership after library upgrade", error)
        }
    }

    private fun handleSceneFailure(error: Exception) {
        val failed = scene ?: return
        viewport.post {
            if (scene === failed && !isDestroyed) {
                closeScene()
                startupFailure(error)
            }
        }
    }

    private fun updateTracking(session: Session, frame: Frame) {
        if (frame.timestamp == 0L) return
        if (!firstFrame) {
            firstFrame = true
            capture.isEnabled = true
            showStartup("")
        }
        if (!depthConfigured) {
            scene?.cameraStream?.let {
                // Blind/low-confidence depth can hide an approximate model completely.
                // Keep the camera composite independent of depth occlusion.
                it.isDepthOcclusionEnabled = false
                depthConfigured = true
            }
        }
        lighting?.update(frame)
        placement?.update(session, frame)
        val now = SystemClock.elapsedRealtime()
        val tracking = frame.camera.trackingState
        if (tracking != lastTracking) {
            Log.i("SanaaAR", "Camera tracking=" + tracking + " reason=" + frame.camera.trackingFailureReason)
            lastTracking = tracking
            trackingLostAt = now
        }
        if (now < messageUntil) return
        val guidance = if (tracking == TrackingState.TRACKING || now - trackingLostAt < 1200L ||
            now - trackingLostAt > 7000L) "" else when (frame.camera.trackingFailureReason) {
            TrackingFailureReason.INSUFFICIENT_LIGHT -> "Өрөөг гэрэлтүүлнэ үү."
            TrackingFailureReason.EXCESSIVE_MOTION -> "Утсаа удаан хөдөлгөнө үү."
            else -> "Камераа хээтэй гадаргуу руу чиглүүлнэ үү."
        }
        if (status.text.toString() != guidance) showStartup(guidance)
    }

    private fun closeScene() {
        val view = scene ?: return
        view.destroy()
        viewport.removeView(view)
    }

    private fun releaseSceneResources(view: ARSceneView) {
        scene = null
        view.onSessionUpdated = null
        view.onSessionFailed = null
        view.onTouchEvent = null
        view.lifecycle = null
        placement?.close()
        placement = null
        lighting?.destroy()
        lighting = null
        depthConfigured = false
        firstFrame = false
        capture.isEnabled = false
        sceneLifecycle = null
        Log.i("SanaaAR", "AR resources released before SceneView engine shutdown")
    }

    override fun onDestroy() {
        closeScene()
        picker.clear()
        super.onDestroy()
    }

    private fun showStartup(text: String, action: String? = null) {
        status.text = text
        status.visibility = if (text.isEmpty()) View.GONE else View.VISIBLE
        retry.visibility = if (action == null) View.GONE else View.VISIBLE
        retry.text = action
    }

    private fun message(text: String) {
        messageUntil = SystemClock.elapsedRealtime() + 3300L
        showStartup(text)
    }

    private fun updateDetail() {
        val item = selection
        val placementText = when (placementStatus) {
            ArPlacementSurface.WORLD -> "Ойролцоо байрлал"
            else -> null
        }
        detail.visibility = if (item == null && placementText == null) View.GONE else View.VISIBLE
        val size = when (item?.quality) {
            null -> null
            "representative" -> "Төстэй 3D загвар"
            "verified" -> null
            else -> "Ойролцоо хэмжээ"
        }
        detail.text = listOfNotNull(item?.name, placementText, size).joinToString(" · ")
    }

    private fun queueProduct(product: ArFurniture) {
        // The editor consumes its pending model on a tracking frame.
        val editor = placement
        if (editor != null) editor.add(product)
        else pendingProduct = product
    }

    private fun createLayout() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val root = FrameLayout(this).apply { setBackgroundColor(FurnitureArPicker.GREEN) }
        viewport = FrameLayout(this)
        root.addView(viewport, FrameLayout.LayoutParams(-1, -1))
        selectionOutline = object : View(this) {
            private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.rgb(190, 233, 191)
                style = Paint.Style.STROKE
                strokeWidth = dp(2).toFloat()
                strokeJoin = Paint.Join.ROUND
            }
            private val path = Path()
            override fun onDraw(canvas: Canvas) {
                if (outline.size != 4) return
                path.reset()
                path.moveTo(outline[0].first, outline[0].second)
                for (i in 1..3) path.lineTo(outline[i].first, outline[i].second)
                path.close()
                canvas.drawPath(path, paint)
            }
        }
        root.addView(selectionOutline, FrameLayout.LayoutParams(-1, -1))

        val controls = FrameLayout(this)
        root.addView(controls, FrameLayout.LayoutParams(-1, -1))
        val back = icon("Буцах", "back") { onBackPressedDispatcher.onBackPressed() }
        controls.addView(back, controlParams(Gravity.TOP or Gravity.START, 14, 10))
        capture = icon("AR зураг хадгалах", "camera", ::captureScene).apply { isEnabled = false }
        controls.addView(capture, controlParams(Gravity.TOP or Gravity.END, 14, 10))
        delete = icon("Сонгосон тавилгыг хасах", "delete") { placement?.deleteSelected() }
        delete.visibility = View.GONE
        controls.addView(delete, controlParams(Gravity.TOP or Gravity.END, 14, 64))

        val notices = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        status = pill().apply { accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE }
        retry = pill().apply {
            setOnClickListener {
                if (text == "Камерын зөвшөөрөл" &&
                    !shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)) {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + packageName)))
                } else {
                    permissionDenied = false
                    prepare()
                }
            }
        }
        notices.addView(status, LinearLayout.LayoutParams(-2, -2))
        notices.addView(retry, LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(6) })
        controls.addView(notices, FrameLayout.LayoutParams(-1, -2, Gravity.TOP).apply {
            topMargin = dp(65)
            marginStart = dp(68)
            marginEnd = dp(68)
        })
        spinner = ProgressBar(this).apply {
            visibility = View.GONE
            contentDescription = "3D загвар ачаалж байна"
            indeterminateTintList = android.content.res.ColorStateList.valueOf(FurnitureArPicker.CREAM)
        }
        controls.addView(spinner, FrameLayout.LayoutParams(dp(30), dp(30), Gravity.CENTER))

        val bottom = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        detail = pill().apply {
            visibility = View.GONE
            maxLines = 2
        }
        bottom.addView(detail, LinearLayout.LayoutParams(-2, -2).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            bottomMargin = dp(7)
        })
        picker = FurnitureArPicker(this, lifecycleScope, ::queueProduct)
        bottom.addView(picker, LinearLayout.LayoutParams(-1, -2))
        controls.addView(bottom, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        ViewCompat.setOnApplyWindowInsetsListener(controls) { _, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            val bottomInset = maxOf(bars.bottom, ime.bottom)
            controls.setPadding(bars.left, bars.top, bars.right, bottomInset)
            picker.resize((controls.height - bars.top - bottomInset).coerceAtLeast(0))
            insets
        }
        controls.addOnLayoutChangeListener { _, _, top, _, bottomEdge, _, oldTop, _, oldBottom ->
            if (bottomEdge - top != oldBottom - oldTop) {
                picker.resize((bottomEdge - top - controls.paddingTop - controls.paddingBottom).coerceAtLeast(0))
            }
        }
        setContentView(root)
    }

    private fun pill() = TextView(this).apply {
        setTextColor(FurnitureArPicker.CREAM)
        background = roundedControl()
        gravity = Gravity.CENTER
        textSize = 13f
        setPadding(dp(12), dp(8), dp(12), dp(8))
    }

    private fun controlParams(gravity: Int, edge: Int, top: Int) =
        FrameLayout.LayoutParams(dp(46), dp(46), gravity).apply {
            topMargin = dp(top)
            marginStart = dp(edge)
            marginEnd = dp(edge)
        }

    private fun roundedControl() = GradientDrawable().apply {
        setColor(Color.argb(220, 28, 61, 47))
        cornerRadius = dp(24).toFloat()
    }

    private fun icon(label: String, type: String, action: () -> Unit) = object : View(this) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            strokeWidth = 1.8f
            color = FurnitureArPicker.CREAM
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        init {
            contentDescription = label
            background = roundedControl()
            isFocusable = true
            setOnClickListener { action() }
        }
        override fun onDraw(canvas: Canvas) {
            val scale = dp(24) / 24f
            canvas.save()
            canvas.translate((width - dp(24)) / 2f, (height - dp(24)) / 2f)
            canvas.scale(scale, scale)
            paint.alpha = if (isEnabled) 255 else 100
            when (type) {
                "back" -> {
                    canvas.drawLine(5f, 12f, 19f, 12f, paint)
                    canvas.drawLine(5f, 12f, 11f, 6f, paint)
                    canvas.drawLine(5f, 12f, 11f, 18f, paint)
                }
                "camera" -> {
                    canvas.drawRoundRect(3f, 6f, 21f, 20f, 3f, 3f, paint)
                    canvas.drawLine(8f, 4f, 15f, 4f, paint)
                    canvas.drawCircle(12f, 13f, 3.5f, paint)
                }
                "delete" -> {
                    canvas.drawLine(4f, 6f, 20f, 6f, paint)
                    canvas.drawLine(9f, 3f, 15f, 3f, paint)
                    canvas.drawRoundRect(7f, 7f, 17f, 21f, 2f, 2f, paint)
                    canvas.drawLine(12f, 10f, 12f, 17f, paint)
                }
            }
            canvas.restore()
        }
    }

    private fun captureScene() {
        val view = scene ?: return
        if (!firstFrame || captureInProgress || !view.holder.surface.isValid) return
        captureInProgress = true
        capture.isEnabled = false
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        fun failed() {
            bitmap.recycle()
            captureInProgress = false
            capture.isEnabled = firstFrame
            message("Зураг хадгалж чадсангүй.")
        }
        try {
            PixelCopy.request(view, bitmap, { result ->
                if (isDestroyed) bitmap.recycle()
                else if (result != PixelCopy.SUCCESS) {
                    Log.w("SanaaAR", "PixelCopy failed: " + result)
                    failed()
                } else lifecycleScope.launch {
                    try {
                        val gallery = withContext(Dispatchers.IO) { saveCapture(bitmap) }
                        message(if (gallery) "Зураг галерейд хадгалагдлаа." else "Зураг SANAA хавтсанд хадгалагдлаа.")
                    } catch (error: IOException) {
                        Log.w("SanaaAR", "Capture could not be saved", error)
                        message("Зураг хадгалж чадсангүй.")
                    } finally {
                        bitmap.recycle()
                        captureInProgress = false
                        capture.isEnabled = firstFrame
                    }
                }
            }, Handler(Looper.getMainLooper()))
        } catch (error: IllegalArgumentException) {
            failed()
        }
    }

    private fun saveCapture(bitmap: Bitmap): Boolean {
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.ROOT).format(Date())
        val name = "SANAA_AR_" + stamp + ".jpg"
        if (Build.VERSION.SDK_INT >= 29) {
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/SANAA")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }) ?: throw IOException("MediaStore insert failed")
            try {
                contentResolver.openOutputStream(uri)?.use {
                    if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 94, it)) throw IOException("JPEG compression failed")
                } ?: throw IOException("MediaStore output unavailable")
                contentResolver.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
            } catch (error: Exception) {
                contentResolver.delete(uri, null, null)
                throw IOException("Could not publish capture", error)
            }
            return true
        }
        val folder = File(getExternalFilesDir("Pictures") ?: filesDir, "SANAA")
        if (!folder.isDirectory && !folder.mkdirs()) throw IOException("Screenshot folder unavailable")
        val target = File(folder, name)
        try {
            target.outputStream().use {
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 94, it)) throw IOException("JPEG compression failed")
            }
        } catch (error: IOException) {
            target.delete()
            throw error
        }
        return false
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()
}
