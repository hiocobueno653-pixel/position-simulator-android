package com.tinghai.campusrun.ui

import android.content.Context
import android.graphics.*
import android.os.SystemClock
import android.view.*
import android.widget.LinearLayout

/** Samples only its content sibling, so the material blurs the content rather than its own controls. */
class GlassNavigation(context: Context) : LinearLayout(context) {
    var reducedTransparency = false
    private var source: View? = null
    private var bitmap: Bitmap? = null
    private var pixels = IntArray(0)
    private var scratch = IntArray(0)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val path = Path()
    private val rect = RectF()
    private var lastCapture = 0L
    private val listener = ViewTreeObserver.OnPreDrawListener { capture(); true }
    init {
        setWillNotDraw(false); setLayerType(View.LAYER_TYPE_HARDWARE, null)
        elevation = context.dp(9).toFloat()
        outlineProvider = object : ViewOutlineProvider() { override fun getOutline(view: View, outline: Outline) { outline.setRoundRect(0, 0, width, height, context.dp(36).toFloat()) } }
        clipToOutline = true
    }
    fun sampleContent(view: View) { source?.viewTreeObserver?.let { if (it.isAlive) it.removeOnPreDrawListener(listener) }; source = view; view.viewTreeObserver.addOnPreDrawListener(listener) }
    private fun capture() {
        val view = source ?: return
        if (reducedTransparency || !isShown || width <= 0 || height <= 0 || SystemClock.uptimeMillis() - lastCapture < 48) return
        lastCapture = SystemClock.uptimeMillis()
        val w = (width / 5).coerceAtLeast(1); val h = (height / 5).coerceAtLeast(1)
        if (bitmap?.width != w || bitmap?.height != h) { bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888); pixels = IntArray(w * h); scratch = IntArray(w * h) }
        val image = bitmap ?: return; image.eraseColor(Palette.background)
        val own = IntArray(2); val other = IntArray(2); getLocationInWindow(own); view.getLocationInWindow(other)
        val c = Canvas(image); c.scale(w.toFloat() / width, h.toFloat() / height); c.translate((other[0] - own[0]).toFloat(), (other[1] - own[1]).toFloat()); view.draw(c)
        image.getPixels(pixels, 0, w, 0, 0, w, h)
        // Two separable box passes are sufficient for this downsampled, small material.
        repeat(2) {
            for (y in 0 until h) for (x in 0 until w) {
                var r = 0; var g = 0; var b = 0
                for (i in -3..3) { val color = pixels[y * w + (x + i).coerceIn(0, w - 1)]; r += Color.red(color); g += Color.green(color); b += Color.blue(color) }
                scratch[y * w + x] = Color.rgb(r / 7, g / 7, b / 7)
            }
            for (y in 0 until h) for (x in 0 until w) {
                var r = 0; var g = 0; var b = 0
                for (i in -3..3) { val color = scratch[(y + i).coerceIn(0, h - 1) * w + x]; r += Color.red(color); g += Color.green(color); b += Color.blue(color) }
                pixels[y * w + x] = Color.rgb(r / 7, g / 7, b / 7)
            }
        }
        image.setPixels(pixels, 0, w, 0, 0, w, h); invalidate()
    }
    override fun onDraw(canvas: Canvas) {
        rect.set(0f, 0f, width.toFloat(), height.toFloat()); val radius = context.dp(36).toFloat()
        path.reset(); path.addRoundRect(rect, radius, radius, Path.Direction.CW)
        canvas.save(); canvas.clipPath(path)
        if (!reducedTransparency) bitmap?.let { canvas.drawBitmap(it, null, rect, paint) }
        paint.style = Paint.Style.FILL
        paint.shader = LinearGradient(0f, 0f, 0f, height.toFloat(), if (reducedTransparency) Color.WHITE else 0xF2FFFFFF.toInt(), if (reducedTransparency) Color.WHITE else 0xDFFFFFFF.toInt(), Shader.TileMode.CLAMP)
        canvas.drawRect(rect, paint); paint.shader = null
        paint.style = Paint.Style.STROKE; paint.strokeWidth = context.dp(1).toFloat(); paint.color = Color.WHITE
        rect.inset(.5f, .5f); canvas.drawRoundRect(rect, radius, radius, paint); canvas.restore()
        paint.style = Paint.Style.FILL
        super.onDraw(canvas)
    }
    override fun onDetachedFromWindow() { source?.viewTreeObserver?.let { if (it.isAlive) it.removeOnPreDrawListener(listener) }; super.onDetachedFromWindow() }
}
