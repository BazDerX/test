package com.example.flutter_application_1

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.InputType
import android.text.TextUtils
import android.util.LruCache
import android.view.Gravity
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.widget.doAfterTextChanged
import io.flutter.FlutterInjector
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

internal data class ArFurniture(
    val id: String,
    val name: String,
    val model: String,
    val thumbnail: String,
    val category: String,
    val quality: String,
    val dimensions: FloatArray,
)

internal class FurnitureArPicker(
    context: Context,
    private val scope: CoroutineScope,
    private val onPick: (ArFurniture) -> Unit,
) : LinearLayout(context) {
    private val filters = LinearLayout(context)
    private val carousel = HorizontalScrollView(context).apply { isHorizontalScrollBarEnabled = false }
    private val grid = ScrollView(context).apply { isFillViewport = true }
    private val search = EditText(context).apply {
        hint = "Тавилга хайх"
        setSingleLine()
        inputType = InputType.TYPE_CLASS_TEXT
        setTextColor(GREEN)
        setHintTextColor(Color.rgb(92, 111, 102))
        setPadding(dp(14), 0, dp(14), 0)
        background = rounded(Color.WHITE, 14)
    }
    private val chevron = ImageView(context).apply {
        setImageResource(R.drawable.ic_catalog_chevron)
        setColorFilter(GREEN)
    }
    private val expand = LinearLayout(context).apply {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER
        isFocusable = true
        contentDescription = "Каталог дэлгэх"
        addView(label("Каталог", GREEN, 15f))
        addView(chevron, LayoutParams(dp(20), dp(20)).apply { marginStart = dp(6) })
        setOnClickListener { setExpanded(!expanded) }
    }
    private val cache = object : LruCache<String, Bitmap>(8 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }
    private val thumbnailJobs = mutableListOf<Job>()
    private val cards = mutableListOf<Pair<String, View>>()
    private var products = emptyList<ArFurniture>()
    private var category: String? = null
    private var selected: String? = null
    private var expanded = false
    private var availableHeight = 0
    private var collapsedImageHeight = 58

    init {
        orientation = VERTICAL
        setPadding(dp(12), dp(2), dp(12), dp(8))
        background = GradientDrawable().apply {
            setColor(CREAM)
            cornerRadii = floatArrayOf(dp(24).toFloat(), dp(24).toFloat(), dp(24).toFloat(), dp(24).toFloat(), 0f, 0f, 0f, 0f)
        }
        isClickable = true
        isFocusableInTouchMode = true
        addView(expand, LayoutParams(-1, dp(48)))
        addView(search, LayoutParams(-1, dp(44)).apply { bottomMargin = dp(6) })
        addView(HorizontalScrollView(context).apply {
            isHorizontalScrollBarEnabled = false
            addView(filters)
        }, LayoutParams(-1, dp(36)))
        addView(carousel, LayoutParams(-1, dp(102)))
        addView(grid, LayoutParams(-1, 0, 1f))
        search.visibility = GONE
        grid.visibility = GONE
        search.doAfterTextChanged { if (expanded) renderProducts() }
    }

    fun bind(items: List<ArFurniture>) {
        products = items
        renderCategories()
        renderProducts()
    }

    fun resize(height: Int) {
        availableHeight = height
        val target = if (expanded) (height * 0.62f).roundToInt().coerceAtLeast(dp(200)) else -2
        val rowHeight = (height * 0.24f).roundToInt().minus(dp(94)).coerceIn(dp(76), dp(102))
        if (!expanded && height > 0 && carousel.layoutParams.height != rowHeight) {
            carousel.layoutParams = carousel.layoutParams.apply { this.height = rowHeight }
            collapsedImageHeight = (rowHeight / resources.displayMetrics.density).roundToInt() - 42
            renderProducts()
        }
        if (layoutParams?.height != target) {
            layoutParams = layoutParams?.apply { this.height = target }
        }
    }

    fun collapse(): Boolean {
        if (!expanded) return false
        setExpanded(false)
        return true
    }

    fun mark(id: String?) {
        selected = id
        cards.forEach { (productId, card) ->
            val active = productId == id
            card.isSelected = active
            card.background = rounded(Color.WHITE, 14, if (active) GREEN else null)
        }
    }

    fun clear() {
        thumbnailJobs.forEach(Job::cancel)
        thumbnailJobs.clear()
        cache.evictAll()
    }

    private fun setExpanded(value: Boolean) {
        expanded = value
        expand.contentDescription = if (value) "Каталог хураах" else "Каталог дэлгэх"
        chevron.animate().rotation(if (value) 180f else 0f).setDuration(180).start()
        search.visibility = if (value) VISIBLE else GONE
        grid.visibility = if (value) VISIBLE else GONE
        carousel.visibility = if (value) GONE else VISIBLE
        if (!value) {
            (context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager)
                .hideSoftInputFromWindow(search.windowToken, 0)
            search.clearFocus()
            search.text.clear()
        }
        resize(availableHeight)
        renderProducts()
    }

    private fun renderCategories() {
        filters.removeAllViews()
        (listOf<String?>(null) + products.map { it.category }.distinct()).forEach { value ->
            val active = value == category
            filters.addView(label(value ?: "Бүгд", if (active) CREAM else GREEN, 12f).apply {
                gravity = Gravity.CENTER
                setPadding(dp(12), 0, dp(12), 0)
                background = rounded(if (active) GREEN else PALE, 16)
                isSelected = active
                setOnClickListener {
                    category = value
                    renderCategories()
                    renderProducts()
                }
            }, LayoutParams(-2, dp(30)).apply { marginEnd = dp(6) })
        }
    }

    private fun renderProducts() {
        thumbnailJobs.forEach(Job::cancel)
        thumbnailJobs.clear()
        cards.clear()
        carousel.removeAllViews()
        grid.removeAllViews()
        val query = search.text.toString().trim()
        val items = products.filter {
            (category == null || it.category == category) &&
                (!expanded || it.name.contains(query, ignoreCase = true) || it.category.contains(query, ignoreCase = true))
        }
        if (items.isEmpty()) {
            val empty = label("Тавилга олдсонгүй.", GREEN, 13f).apply { gravity = Gravity.CENTER }
            if (expanded) grid.addView(empty) else carousel.addView(empty)
        } else if (expanded) {
            val rows = LinearLayout(context).apply { orientation = VERTICAL }
            items.chunked(3).forEach { group ->
                rows.addView(LinearLayout(context).apply {
                    group.forEach { product ->
                        addView(card(product, 84), LayoutParams(0, dp(134), 1f).apply { marginEnd = dp(6) })
                    }
                    repeat(3 - group.size) { addView(View(context), LayoutParams(0, 1, 1f)) }
                }, LayoutParams(-1, -2).apply { bottomMargin = dp(6) })
            }
            grid.addView(rows)
        } else {
            carousel.addView(LinearLayout(context).apply {
                items.forEach { product ->
                    addView(card(product, collapsedImageHeight), LayoutParams(dp(99), -1).apply { marginEnd = dp(7) })
                }
            })
        }
        mark(selected)
    }

    private fun card(product: ArFurniture, imageHeight: Int): View {
        val image = ImageView(context).apply { scaleType = ImageView.ScaleType.FIT_CENTER }
        val card = LinearLayout(context).apply {
            orientation = VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(4), dp(4), dp(4), dp(2))
            addView(image, LayoutParams(-1, dp(imageHeight)))
            addView(label(product.name, GREEN, 11f).apply {
                gravity = Gravity.CENTER
                maxLines = 2
                ellipsize = TextUtils.TruncateAt.END
            }, LayoutParams(-1, 0, 1f))
            contentDescription = product.name
            setOnClickListener {
                collapse()
                onPick(product)
            }
        }
        cards += product.id to card
        val cached = cache.get(product.thumbnail)
        if (cached != null) image.setImageBitmap(cached)
        else thumbnailJobs += scope.launch {
            val bitmap = withContext(Dispatchers.IO) { thumbnail(product.thumbnail) }
            if (bitmap != null) {
                cache.put(product.thumbnail, bitmap)
                image.setImageBitmap(bitmap)
            }
        }
        return card
    }

    private fun thumbnail(path: String): Bitmap? = try {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(path)
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.assets.open(key).use { BitmapFactory.decodeStream(it, null, options) }
        var sample = 1
        while (maxOf(options.outWidth, options.outHeight) / sample > 360) sample *= 2
        options.inJustDecodeBounds = false
        options.inSampleSize = sample
        context.assets.open(key).use { BitmapFactory.decodeStream(it, null, options) }
    } catch (error: java.io.IOException) {
        null
    }

    private fun label(value: String, color: Int, size: Float) = TextView(context).apply {
        text = value
        textSize = size
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        setTextColor(color)
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

    private fun rounded(color: Int, radius: Int, stroke: Int? = null) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
        if (stroke != null) setStroke(dp(2), stroke)
    }

    companion object {
        val GREEN = Color.rgb(28, 61, 47)
        val CREAM = Color.rgb(248, 246, 239)
        private val PALE = Color.rgb(232, 235, 226)
    }
}
