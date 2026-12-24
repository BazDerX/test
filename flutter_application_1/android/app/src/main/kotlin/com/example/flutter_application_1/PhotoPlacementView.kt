package com.example.flutter_application_1

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.util.Base64
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject
import org.json.JSONTokener
import java.io.ByteArrayInputStream
import java.io.FileNotFoundException

class PhotoPlacementViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        PhotoPlacementView(context, viewId, messenger, args as ByteArray)
}

@SuppressLint("SetJavaScriptEnabled")
private class PhotoPlacementView(
    context: Context,
    id: Int,
    messenger: BinaryMessenger,
    private val photo: ByteArray,
) : PlatformView {
    private val view = WebView(context)
    private val channel = MethodChannel(messenger, "sanaa/photo_placement/$id")
    private var startup: MethodChannel.Result? = null
    private var preview: MethodChannel.Result? = null
    private var ready = false
    private var loading: MethodChannel.Result? = null
    private var failure: String? = null
    private var disposed = false

    init {
        view.settings.javaScriptEnabled = true
        view.settings.allowFileAccess = false
        view.settings.allowContentAccess = false
        view.settings.textZoom = 100
        view.isVerticalScrollBarEnabled = false
        view.isHorizontalScrollBarEnabled = false
        view.addJavascriptInterface(Bridge(), "PhotoPlacement")
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                request.url.toString() != "$origin/placement_android.html"

            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) =
                localResource(request.url)

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) fail(error.description.toString())
            }
        }
        channel.setMethodCallHandler(::handleCall)
        view.loadUrl("$origin/placement_android.html")
    }

    private fun localResource(uri: Uri): WebResourceResponse {
        val path = uri.path.orEmpty()
        if (uri.scheme == "https" && uri.authority == host) {
            if (path == "/room-photo") {
                val mime = if (photo.firstOrNull() == 0xff.toByte()) "image/jpeg" else "image/png"
                return WebResourceResponse(mime, null, ByteArrayInputStream(photo))
            }
            val asset = when {
                path in scripts -> "web$path"
                modelPath.matches(path) -> path.removePrefix("/assets/")
                else -> null
            }
            if (asset != null) {
                val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
                val type = when {
                    path.endsWith(".html") -> "text/html"
                    path.endsWith(".js") -> "text/javascript"
                    else -> "model/gltf-binary"
                }
                try {
                    return WebResourceResponse(type, if (path.endsWith(".glb")) null else "UTF-8",
                        view.context.assets.open(key))
                } catch (_: FileNotFoundException) {
                    // Report a missing asset to the local GLB loader.
                }
            }
        }
        return WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", emptyMap(),
            ByteArrayInputStream(ByteArray(0)))
    }

    private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) {
            result.error("closed", "Photo placement closed", null)
            return
        }
        when (call.method) {
            "ready" -> {
                when {
                    failure != null -> result.error("renderer", failure, null)
                    ready -> result.success(null)
                    else -> startup = result
                }
            }
            "load" -> {
                val path = call.arguments as String
                if (!modelPath.matches("/assets/$path") || loading != null) {
                    result.error("model", "Invalid or busy model request", null)
                    return
                }
                loading = result
                view.evaluateJavascript("sanaaAndroid.load(${JSONObject.quote(path)})", null)
            }
            "draw" -> {
                val args = call.arguments as List<*>
                val json = JSONObject.quote(args[0] as String)
                val width = args[1] as Int
                val height = args[2] as Int
                view.evaluateJavascript("sanaaAndroid.draw($json,$width,$height)", null)
                result.success(null)
            }
            "pick" -> {
                val args = call.arguments as List<*>
                val x = args[0] as Double
                val y = args[1] as Double
                view.evaluateJavascript("sanaaAndroid.pick($x,$y)") { value ->
                    result.success(value?.let { JSONTokener(it).nextValue() as? String })
                }
            }
            "preview" -> {
                if (preview != null) {
                    result.error("busy", "Preview already pending", null)
                    return
                }
                preview = result
                view.evaluateJavascript("sanaaAndroid.preview()", null)
            }
            else -> result.notImplemented()
        }
    }

    private fun fail(message: String) {
        if (disposed) return
        failure = message
        startup?.error("renderer", message, null)
        startup = null
    }

    private inner class Bridge {
        @JavascriptInterface
        fun loaded(value: String) {
            view.post {
                loading?.success(value)
                loading = null
            }
        }

        @JavascriptInterface
        fun loadFailed(message: String) {
            view.post {
                loading?.error("model", message, null)
                loading = null
            }
        }

        @JavascriptInterface
        fun ready() {
            view.post {
                if (!disposed && failure == null) {
                    ready = true
                    startup?.success(null)
                    startup = null
                }
            }
        }

        @JavascriptInterface
        fun failed(message: String) { view.post { fail(message) } }

        @JavascriptInterface
        fun previewReady(value: String) {
            val bytes = Base64.decode(value, Base64.DEFAULT)
            view.post {
                preview?.success(bytes)
                preview = null
            }
        }

        @JavascriptInterface
        fun previewFailed(message: String) {
            view.post {
                preview?.error("preview", message, null)
                preview = null
            }
        }
    }

    override fun getView(): View = view

    override fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        startup?.error("closed", "Photo placement closed", null)
        loading?.error("closed", "Photo placement closed", null)
        loading = null
        preview?.error("closed", "Photo placement closed", null)
        startup = null
        preview = null
        view.removeJavascriptInterface("PhotoPlacement")
        view.destroy()
    }

    companion object {
        private const val host = "appassets.androidplatform.net"
        private const val origin = "https://$host"
        private val scripts = setOf(
            "/placement_android.html", "/placement_android.js", "/placement_renderer.js",
            "/vendor/three/three.module.min.js", "/vendor/three/three.core.min.js",
            "/vendor/three/GLTFLoader.js", "/vendor/three/BufferGeometryUtils.js",
        )
        private val modelPath = Regex("/assets/assets/models/[A-Za-z0-9_-]+[.]glb")
    }
}
