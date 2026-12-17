package com.tinghai.campusrun.ui

import android.content.Context
import android.graphics.*
import android.util.LruCache
import android.view.*
import com.tinghai.campusrun.core.*
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.lang.ref.WeakReference
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import kotlin.math.*

/** Native Web Mercator map. Routes remain GCJ-02; OSM tiles and projection use WGS-84. */
class RouteMapView(context: Context) : View(context) {
    val points = ArrayList<Coord>()
    var center = Coord(31.230416, 121.473701)
    var zoom = 16
        private set
    var editable = true
    var interactive = true
    var marker: Coord? = null
    var onChanged: (() -> Unit)? = null
    var layer = MapLayer.from(com.tinghai.campusrun.Graph.store.getString("mapLayer"))
        private set
    var closedPreview = com.tinghai.campusrun.Graph.engine.closedRoute
    var onLayerChanged: (() -> Unit)? = null
    private var dragIndex = -1
    private var downX = 0f; private var downY = 0f; private var lastX = 0f; private var lastY = 0f
    private var moved = false; private var scaled = false
    private val density = resources.displayMetrics.density
    private val tileSize get() = 256.0 * density
    private val source get() = com.tinghai.campusrun.Graph.store.getString(if (layer == MapLayer.ROAD) "tileSource" else "satelliteSource", layer.template)!!
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val scale = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        private var accumulated = 1f
        override fun onScaleBegin(detector: ScaleGestureDetector): Boolean { accumulated = 1f; scaled = true; return true }
        override fun onScale(detector: ScaleGestureDetector): Boolean {
            accumulated *= detector.scaleFactor
            if (accumulated > 1.4f) { zoomBy(1); accumulated = 1f }
            if (accumulated < .7f) { zoomBy(-1); accumulated = 1f }
            return true
        }
    })
    init { contentDescription = "地图，点击添加路线点，拖动平移，双指缩放"; isFocusable = true; clipToOutline = true; background = roundBg(Palette.soft, context.dp(18).toFloat()) }
    fun setPoints(p: List<Coord>) { points.clear(); points.addAll(p); invalidate() }
    fun centerOn(c: Coord) { center = c; invalidate() }
    fun zoomBy(delta: Int) { zoom = (zoom + delta).coerceIn(3, 19); invalidate() }
    fun restoreCamera(c: Coord, level: Int) { center = c; zoom = level.coerceIn(3, 19); invalidate() }
    fun selectLayer(value: MapLayer) { layer = value; com.tinghai.campusrun.Graph.store.putString("mapLayer", value.name); invalidate(); onLayerChanged?.invoke() }
    private fun world(c: Coord): Pair<Double, Double> {
        val w = Geo.gcjToWGS(c); val n = tileSize * (1 shl zoom)
        val lat = Math.toRadians(w.lat.coerceIn(-85.0, 85.0))
        return (w.lng + 180) / 360 * n to (1 - ln(tan(lat) + 1 / cos(lat)) / Math.PI) / 2 * n
    }
    private fun coordinate(x: Double, y: Double): Coord {
        val n = tileSize * (1 shl zoom)
        return Geo.wgsToGCJ(Coord(Math.toDegrees(atan(sinh(Math.PI * (1 - 2 * y.coerceIn(0.0, n) / n)))), ((x / n * 360 + 180) % 360 + 360) % 360 - 180))
    }
    fun toScreen(c: Coord): Pair<Float, Float> { val p = world(c); val mid = world(center); val worldWidth = tileSize * (1 shl zoom); var dx = p.first - mid.first; if (dx > worldWidth / 2) dx -= worldWidth; if (dx < -worldWidth / 2) dx += worldWidth; return (width / 2 + dx).toFloat() to (height / 2 + p.second - mid.second).toFloat() }
    fun fromScreen(x: Float, y: Float): Coord { val mid = world(center); return coordinate(mid.first + x - width / 2, mid.second + y - height / 2) }
    fun fitRoute() {
        if (points.isEmpty()) return
        val minLat = points.minOf { it.lat }; val maxLat = points.maxOf { it.lat }
        val minLng = points.minOf { it.lng }; val maxLng = points.maxOf { it.lng }
        center = Coord((minLat + maxLat) / 2, (minLng + maxLng) / 2)
        zoom = 18
        while (zoom > 3) {
            val a = toScreen(Coord(minLat, minLng)); val b = toScreen(Coord(maxLat, maxLng))
            if (abs(a.first - b.first) < width * .7 && abs(a.second - b.second) < height * .65) break
            zoom--
        }
        invalidate()
    }
    override fun onDraw(canvas: Canvas) {
        canvas.drawColor(Color.rgb(232, 239, 234))
        val mid = world(center); val left = mid.first - width / 2; val top = mid.second - height / 2
        var visible = 0; var loaded = 0
        for (tx in floor(left / tileSize).toInt()..floor((left + width) / tileSize).toInt()) {
            for (ty in floor(top / tileSize).toInt()..floor((top + height) / tileSize).toInt()) {
                if (ty !in 0 until (1 shl zoom)) continue
                visible++
                val n = 1 shl zoom; val key = "$zoom/${((tx % n) + n) % n}/$ty"
                val rect = RectF((tx * tileSize - left).toFloat(), (ty * tileSize - top).toFloat(), ((tx + 1) * tileSize - left).toFloat(), ((ty + 1) * tileSize - top).toFloat())
                val tile = Tiles.get(context, key, source, this)
                if (tile != null) { canvas.drawBitmap(tile, null, rect, null); loaded++ }
                else { paint.color = Color.rgb(213, 225, 217); paint.style = Paint.Style.STROKE; paint.strokeWidth = density; canvas.drawRect(rect, paint) }
            }
        }
        if (points.size >= 2) {
            val path = Path(); points.forEachIndexed { i, c -> val p = toScreen(c); if (i == 0) path.moveTo(p.first, p.second) else path.lineTo(p.first, p.second) }; if (closedPreview) path.close()
            paint.style = Paint.Style.STROKE; paint.strokeJoin = Paint.Join.ROUND; paint.strokeWidth = 7 * density; paint.color = Color.WHITE; canvas.drawPath(path, paint)
            paint.strokeWidth = 3.5f * density; paint.color = Palette.primary; canvas.drawPath(path, paint)
        }
        paint.style = Paint.Style.FILL
        points.forEachIndexed { i, c ->
            if (i == 0 || points.size <= 18 || !closedPreview && i == points.lastIndex) {
                val p = toScreen(c); paint.color = Color.WHITE; canvas.drawCircle(p.first, p.second, (if (i == 0) 10 else 5) * density, paint)
                paint.color = Palette.primary; canvas.drawCircle(p.first, p.second, (if (i == 0) 7 else 3) * density, paint)
                if (i == 0) { paint.color = Color.WHITE; paint.textSize = 9 * density; paint.textAlign = Paint.Align.CENTER; canvas.drawText("起", p.first, p.second + 3 * density, paint) }
            }
        }
        marker?.let { val p = toScreen(it); paint.color = 0x332076DE; canvas.drawCircle(p.first, p.second, 16 * density, paint); paint.color = Color.WHITE; canvas.drawCircle(p.first, p.second, 9 * density, paint); paint.color = Color.rgb(32, 118, 222); canvas.drawCircle(p.first, p.second, 6 * density, paint) }
        paint.textAlign = Paint.Align.LEFT; paint.textSize = 10 * density
        paint.color = Color.WHITE; canvas.drawRect(0f, height - 24 * density, width.toFloat(), height.toFloat(), paint)
        paint.color = Palette.muted; canvas.drawText(layer.attribution + " · 来源", 8 * density, height - 8 * density, paint)
        if (loaded < visible) { paint.textAlign = Paint.Align.RIGHT; canvas.drawText(if (loaded == 0) "底图加载中 / 无网络" else "底图加载中", width - 8 * density, 18 * density, paint) }
    }
    override fun onTouchEvent(e: MotionEvent): Boolean {
        if (!interactive) return false
        scale.onTouchEvent(e)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                parent.requestDisallowInterceptTouchEvent(true); downX = e.x; downY = e.y; lastX = e.x; lastY = e.y; moved = false; scaled = false; dragIndex = -1
                if (editable) dragIndex = points.indices.minByOrNull { val p = toScreen(points[it]); hypot(e.x - p.first, e.y - p.second) }?.takeIf { val p = toScreen(points[it]); hypot(e.x - p.first, e.y - p.second) < 20 * density } ?: -1
            }
            MotionEvent.ACTION_MOVE -> if (!scale.isInProgress && !scaled) {
                if (hypot(e.x - downX, e.y - downY) > 6 * density) moved = true
                if (moved) {
                    if (dragIndex >= 0) points[dragIndex] = fromScreen(e.x, e.y)
                    else { val p = world(center); center = coordinate(p.first - e.x + lastX, p.second - e.y + lastY) }
                    invalidate()
                }
                lastX = e.x; lastY = e.y
            }
            MotionEvent.ACTION_UP -> {
                if (!moved && !scaled && e.y > height - 24 * density) {
                    android.app.AlertDialog.Builder(context).setTitle("地图来源").setMessage(layer.attribution + if (layer == MapLayer.SATELLITE) "\nSource: Esri, Vantor, Earthstar Geographics, and the GIS User Community.\n影像拍摄时间和清晰度随区域而异，属于卫星／航空影像，不是实时画面。" else "\n地图数据遵循 OpenStreetMap ODbL 许可。")
                        .setPositiveButton("查看来源") { _, _ -> runCatching { context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(layer.copyrightUrl))) } }.setNegativeButton("关闭", null).show()
                    parent.requestDisallowInterceptTouchEvent(false); return true
                }
                if (!moved && !scaled && editable && dragIndex < 0 && points.size < 2000) { points.add(fromScreen(e.x, e.y)); invalidate(); onChanged?.invoke(); performClick() }
                if (moved && dragIndex >= 0) onChanged?.invoke()
                parent.requestDisallowInterceptTouchEvent(false); dragIndex = -1
            }
            MotionEvent.ACTION_CANCEL -> { parent.requestDisallowInterceptTouchEvent(false); dragIndex = -1 }
        }
        return true
    }
    override fun performClick(): Boolean { super.performClick(); return true }

    private object Tiles {
        val cache = LruCache<String, Bitmap>(96)
        val pending = ConcurrentHashMap.newKeySet<String>()
        val retry = ConcurrentHashMap<String, Long>()
        val executor = Executors.newFixedThreadPool(3)
        fun get(context: Context, key: String, source: String, view: View): Bitmap? {
            val cacheKey = "${source.hashCode()}_$key"
            cache.get(cacheKey)?.let { return it }
            if ((retry[cacheKey] ?: 0) > System.currentTimeMillis()) { view.postInvalidateDelayed(10000); return null }
            if (!pending.add(cacheKey)) { view.postInvalidateDelayed(500); return null }
            val target = WeakReference(view); val dir = File(context.applicationContext.cacheDir, "map-tiles")
            executor.execute {
                var connection: HttpURLConnection? = null
                try {
                    dir.mkdirs(); val file = File(dir, cacheKey.replace('/', '_') + ".png")
                    val fresh = file.exists() && System.currentTimeMillis() - file.lastModified() < 7L * 24 * 3600 * 1000
                    var bitmap = if (file.exists()) BitmapFactory.decodeFile(file.path) else null
                    if (!fresh || bitmap == null) {
                        val parts = key.split('/')
                        connection = URL(source.replace("{z}", parts[0]).replace("{x}", parts[1]).replace("{y}", parts[2])).openConnection() as HttpURLConnection
                        connection.connectTimeout = 8000; connection.readTimeout = 8000
                        connection.setRequestProperty("User-Agent", "PositionSimulator-Android/${CampusRunConstants.VERSION} (com.tinghai.campusrun)")
                        if (file.exists()) connection.ifModifiedSince = file.lastModified()
                        when (connection.responseCode) {
                            200 -> { val bytes = connection.inputStream.use { it.readBytes() }; val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size); if (decoded != null) { file.writeBytes(bytes); bitmap = decoded } }
                            304 -> file.setLastModified(System.currentTimeMillis())
                            else -> { android.util.Log.w("PositionMap", "Tile HTTP ${connection.responseCode}"); retry[cacheKey] = System.currentTimeMillis() + 60000 }
                        }
                    }
                    if (bitmap != null) cache.put(cacheKey, bitmap) else retry[cacheKey] = System.currentTimeMillis() + 60000
                } catch (e: Exception) { android.util.Log.w("PositionMap", "Tile: ${e.javaClass.simpleName}: ${e.message}"); retry[cacheKey] = System.currentTimeMillis() + 60000 }
                finally { connection?.disconnect(); pending.remove(cacheKey); target.get()?.postInvalidate() }
            }
            return null
        }
    }
}
