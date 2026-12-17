package com.tinghai.campusrun.ui

import android.app.Activity
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.*
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.view.*
import android.widget.*
import androidx.core.graphics.PathParser

object Palette {
    val background = Color.rgb(242, 243, 248)
    val surface = Color.WHITE
    val ink = Color.rgb(24, 25, 31)
    val muted = Color.rgb(91, 96, 109)
    val primary = Color.rgb(0, 100, 217)
    val soft = Color.rgb(229, 239, 255)
    val line = Color.rgb(226, 229, 237)
    val error = Color.rgb(190, 39, 53)
}

fun Context.dp(v: Int): Int = (v * resources.displayMetrics.density + .5f).toInt()
fun Context.tv(text: String, size: Float = 14f, color: Int = Palette.ink): TextView = TextView(this).apply {
    this.text = text; textSize = size; setTextColor(color); setLineSpacing(dp(3).toFloat(), 1f)
}
fun Context.btn(text: String, onClick: View.OnClickListener): Button = Button(this).apply {
    this.text = text; textSize = 14f; isAllCaps = false; minHeight = dp(48); stateListAnimator = null; elevation = 0f
    setTypeface(android.graphics.Typeface.create("sans-serif-medium", Typeface.NORMAL)); setPadding(dp(12), dp(8), dp(12), dp(8))
    setTextColor(Palette.primary); background = RippleDrawable(ColorStateList.valueOf(0x200064D9), roundBg(Palette.soft, dp(20).toFloat()), null)
    setOnClickListener(onClick)
    setOnTouchListener { v, event ->
        if (android.animation.ValueAnimator.areAnimatorsEnabled()) {
            v.animate().cancel(); val target = if (event.actionMasked == MotionEvent.ACTION_DOWN) .975f else 1f
            if (event.actionMasked in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL)) v.animate().scaleX(target).scaleY(target).setDuration(140).setInterpolator(android.view.animation.PathInterpolator(.2f, .8f, .2f, 1f)).start()
        }
        false
    }
}
fun Context.primaryButton(text: String, onClick: View.OnClickListener): Button = btn(text, onClick).apply {
    setTextColor(ColorStateList(arrayOf(intArrayOf(-android.R.attr.state_enabled), intArrayOf()), intArrayOf(Palette.muted, Color.WHITE)))
    backgroundTintList = ColorStateList(arrayOf(intArrayOf(-android.R.attr.state_enabled), intArrayOf()), intArrayOf(Palette.line, Palette.primary))
}
fun roundBg(color: Int, radius: Float, stroke: Int = 0, strokeColor: Int = 0): GradientDrawable = GradientDrawable().apply {
    setColor(color); cornerRadius = radius; if (stroke > 0) setStroke(stroke, strokeColor)
}
fun Context.vbox(pad: Int = 16): LinearLayout = LinearLayout(this).apply {
    orientation = LinearLayout.VERTICAL; setPadding(dp(pad), dp(pad), dp(pad), dp(pad))
}
fun Context.hbox(): LinearLayout = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
fun TextView.bold(): TextView = apply { typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL); if (textSize / resources.displayMetrics.scaledDensity >= 22) letterSpacing = -.02f }
fun Context.space(h: Int): View = View(this).apply { layoutParams = LinearLayout.LayoutParams(1, dp(h)) }
fun Context.divider(): View = View(this).apply { setBackgroundColor(Palette.line); layoutParams = LinearLayout.LayoutParams(-1, dp(1)) }
fun Context.card(pad: Int = 16): LinearLayout = vbox(pad).apply { background = roundBg(Palette.surface, dp(24).toFloat()) }
fun Context.field(hintText: String, value: String = ""): EditText = EditText(this).apply {
    hint = hintText; setText(value); textSize = 16f; setTextColor(Palette.ink); setHintTextColor(Palette.muted)
    minHeight = dp(52); setPadding(dp(12), dp(8), dp(12), dp(8)); isSingleLine = true
    background = roundBg(Color.WHITE, dp(16).toFloat(), dp(1), Palette.line)
}

class AppIcon(private val name: String, private val tint: Int = Palette.primary) : Drawable() {
    private val paths = mapOf(
        "pin" to "M12,22 C12,22 4,14 4,9 A8,8 0,1 1,20,9 C20,14 12,22 12,22 M15,9 A3,3 0,1 1,9,9 A3,3 0,1 1,15,9",
        "route" to "M6,7 A2,2 0,1 1,6,3 A2,2 0,1 1,6,7 M8,5 L16,5 Q21,5 21,10 Q21,14 16,14 L8,14 Q3,14 3,18 Q3,21 7,21 L16,21 M20,21 A2,2 0,1 1,16,21 A2,2 0,1 1,20,21",
        "history" to "M4,5 L4,10 L9,10 M4,10 A9,9 0,1 1,4,17 M12,7 L12,12 L16,14",
        "settings" to "M4,6 L20,6 M4,12 L20,12 M4,18 L20,18 M8,3 L8,9 M16,9 L16,15 M10,15 L10,21",
        "play" to "M8,5 L20,12 L8,19 Z",
        "pause" to "M8,5 L8,19 M16,5 L16,19",
        "stop" to "M6,6 L18,6 L18,18 L6,18 Z",
        "plus" to "M12,5 L12,19 M5,12 L19,12",
        "back" to "M14,5 L7,12 L14,19 M7,12 L21,12",
        "chevron" to "M9,5 L16,12 L9,19",
        "check" to "M5,12 L10,17 L20,6",
        "locate" to "M12,2 L12,5 M12,19 L12,22 M2,12 L5,12 M19,12 L22,12 M19,12 A7,7 0,1 1,5,12 A7,7 0,1 1,19,12 M13,12 A1,1 0,1 1,11,12 A1,1 0,1 1,13,12",
        "info" to "M21,12 A9,9 0,1 1,3,12 A9,9 0,1 1,21,12 M12,11 L12,17 M12,7 L12,7.1",
        "file" to "M6,3 L14,3 L20,9 L20,21 L6,21 Z M14,3 L14,9 L20,9 M10,13 L16,13 M10,17 L16,17",
        "shield" to "M12,2 L21,6 L20,14 Q18,20 12,22 Q6,20 4,14 L3,6 Z M8,12 L11,15 L16,9",
        "map" to "M3,5 L9,3 L15,5 L21,3 L21,19 L15,21 L9,19 L3,21 Z M9,3 L9,19 M15,5 L15,21"
        ,"nfc" to "M5,3 L14,3 L14,21 L5,21 Z M8,17 L11,17 M18,8 Q23,12 18,16 M16,10 Q19,12 16,14"
    )
    private val path = PathParser.createPathFromPathData(paths[name] ?: paths.getValue("info"))!!
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = tint; style = Paint.Style.STROKE; strokeWidth = 1.8f; strokeJoin = Paint.Join.ROUND; strokeCap = Paint.Cap.ROUND }
    override fun draw(canvas: Canvas) { canvas.save(); canvas.translate(bounds.left.toFloat(), bounds.top.toFloat()); canvas.scale(bounds.width() / 24f, bounds.height() / 24f); canvas.drawPath(path, paint); canvas.restore() }
    override fun setAlpha(alpha: Int) { paint.alpha = alpha }
    override fun setColorFilter(colorFilter: ColorFilter?) { paint.colorFilter = colorFilter }
    @Deprecated("Deprecated") override fun getOpacity() = PixelFormat.TRANSLUCENT
    override fun getIntrinsicWidth() = 24
    override fun getIntrinsicHeight() = 24
}

fun Context.icon(name: String, color: Int = Palette.primary, size: Int = 24): ImageView = ImageView(this).apply {
    setImageDrawable(AppIcon(name, color)); layoutParams = LinearLayout.LayoutParams(dp(size), dp(size)); importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
}
fun Context.iconButton(name: String, description: String, onClick: () -> Unit): ImageButton = ImageButton(this).apply {
    scaleType = ImageView.ScaleType.FIT_CENTER
    setImageDrawable(AppIcon(name)); contentDescription = description; setPadding(dp(12), dp(12), dp(12), dp(12))
    background = RippleDrawable(ColorStateList.valueOf(Palette.soft), roundBg(0xEFFFFFFF.toInt(), dp(24).toFloat(), dp(1), Color.WHITE), null)
    layoutParams = LinearLayout.LayoutParams(dp(48), dp(48)); setOnClickListener { onClick() }
}
fun Context.actionRow(title: String, subtitle: String, name: String = "chevron", action: () -> Unit): LinearLayout = hbox().apply {
    minimumHeight = dp(64); setPadding(dp(4), dp(10), dp(4), dp(10))
    val col = vbox(0); col.addView(tv(title, 16f).bold()); col.addView(tv(subtitle, 12f, Palette.muted))
    addView(col, LinearLayout.LayoutParams(0, -2, 1f)); addView(icon(name))
    background = RippleDrawable(ColorStateList.valueOf(Palette.soft), null, roundBg(Color.WHITE, 0f))
    isFocusable = true; setOnClickListener { action() }
}
fun Context.layerSelector(map: RouteMapView): LinearLayout = hbox().apply {
    val container = this
    background = roundBg(0xEDFFFFFF.toInt(), dp(24).toFloat(), dp(1), Color.WHITE)
    setPadding(dp(4), dp(4), dp(4), dp(4)); elevation = dp(3).toFloat()
    fun renderChoices() {
        container.removeAllViews()
        com.tinghai.campusrun.core.MapLayer.entries.forEach { layer ->
            container.addView(btn(layer.title) { map.selectLayer(layer) }.apply {
                contentDescription = "切换${layer.title}地图"; isSelected = map.layer == layer
                backgroundTintList = ColorStateList.valueOf(if (map.layer == layer) Palette.soft else Color.WHITE)
            }, LinearLayout.LayoutParams(dp(64), dp(48)))
        }
    }
    map.onLayerChanged = { renderChoices() }; renderChoices()
}
fun Activity.installRoot(root: View) {
    window.statusBarColor = Palette.background; window.navigationBarColor = Palette.surface
    window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
    root.setOnApplyWindowInsetsListener { v, insets ->
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            val safe = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.ime())
            v.setPadding(safe.left, safe.top, safe.right, safe.bottom)
        } else {
            @Suppress("DEPRECATION")
            v.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop, insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
        }
        insets
    }
    setContentView(root); root.requestApplyInsets()
}
fun Activity.subpage(title: String, body: View, scroll: Boolean = true, back: (() -> Unit)? = null) {
    val root = vbox(0).apply { setBackgroundColor(Palette.background) }
    val bar = hbox(); bar.setPadding(dp(12), 0, dp(12), 0); bar.addView(iconButton("back", "返回") { if (back == null) finish() else back() }); bar.addView(tv(title, 24f).bold())
    root.addView(bar, LinearLayout.LayoutParams(-1, dp(64)))
    root.addView(if (scroll) ScrollView(this).apply { isFillViewport = true; addView(body) } else body, LinearLayout.LayoutParams(-1, 0, 1f))
    installRoot(root)
}
