package com.positionsimulator.ui

import android.app.Activity
import android.content.Context
import android.graphics.*
import android.os.Bundle
import android.view.*
import android.widget.*
import com.amap.api.maps.*
import com.amap.api.maps.model.*
import com.positionsimulator.Graph
import com.positionsimulator.core.*

/** Official AMap renderer. Route points and the camera are GCJ-02, with no second conversion. */
class RouteMapView(context: Context) : FrameLayout(context) {
    val points = ArrayList<Coord>()
    var center = Geo.wgsToGCJ(Coord(31.230416, 121.473701))
        private set
    var zoom = 16
        private set
    var editable = true
    var interactive = true
    var marker: Coord? = null
        set(value) { field = value; renderPosition() }
    var onChanged: (() -> Unit)? = null
    var onPointClick: ((Int) -> Unit)? = null
    var onLongPress: ((Coord) -> Unit)? = null
    var onPoiClick: ((String, Coord) -> Unit)? = null
    var layer = MapLayer.from(Graph.store.getString("mapLayer"))
        private set
    var closedPreview = Graph.engine.closedRoute
    var onLayerChanged: (() -> Unit)? = null
    private var nativeView: TextureMapView? = null
    private var nativeMap: AMap? = null
    private var resumed = false
    private var released = false
    private var pendingFit = false
    private var pendingState: Bundle? = null
    private var whiteLine: Polyline? = null
    private var blueLine: Polyline? = null
    private var positionMarker: Marker? = null
    private val handles = ArrayList<Marker>()
    private var previousPoints: List<Coord>? = null
    private var lastEditable = false
    private val density get() = resources.displayMetrics.density
    private val startIcon by lazy { dotIcon(true, true) }
    private val pointIcon by lazy { dotIcon(false, false) }
    private val positionIcon by lazy { dotIcon(true, false) }
    private var message: TextView? = null
    private val loadTimeout = Runnable {
        message?.text = "高德地图未加载，请检查网络、Key 和签名；可到设置中检查"
    }

    init {
        contentDescription = "高德地图，点按添加路线点，拖动点位调整，双指缩放"
        clipToOutline = true; background = roundBg(Palette.soft, context.dp(18).toFloat())
    }
    override fun onAttachedToWindow() { super.onAttachedToWindow(); initializeMap() }
    override fun onDetachedFromWindow() { destroyMap(); super.onDetachedFromWindow() }
    private fun initializeMap() {
        if (released || nativeView != null) return
        removeAllViews()
        val activity = context as Activity
        if (!AmapAccess.ready) {
            val body = context.vbox(16).apply { gravity = Gravity.CENTER }
            body.addView(context.tv(if (!AmapAccess.consent) "启用高德地图" else "需要配置高德 Android Key", 18f).bold())
            body.addView(context.tv("使用高德标准／卫星地图与地点搜索。已有路线仍可用于位置模拟。", 13f, Palette.muted))
            body.addView(context.btn(if (!AmapAccess.consent) "阅读说明并启用" else "配置高德地图") {
                if (!AmapAccess.consent) AmapAccess.showConsent(activity) { activity.recreate() }
                else AmapAccess.showSettings(activity) { activity.recreate() }
            })
            addView(body, LayoutParams(-1, -1)); return
        }
        try {
            AmapAccess.initialize()
            val view = TextureMapView(context); nativeView = view
            addView(view, LayoutParams(-1, -1)); view.onCreate(pendingState)
            val map = view.map; nativeMap = map
            map.uiSettings.apply {
                setAllGesturesEnabled(interactive)
                isZoomControlsEnabled = false; isMyLocationButtonEnabled = false
                isScaleControlsEnabled = true; isRotateGesturesEnabled = false; isTiltGesturesEnabled = false
            }
            map.isMyLocationEnabled = false
            map.mapType = if (layer == MapLayer.SATELLITE) AMap.MAP_TYPE_SATELLITE else AMap.MAP_TYPE_NORMAL
            map.setOnCameraChangeListener(object : AMap.OnCameraChangeListener {
                override fun onCameraChange(position: CameraPosition) { center = position.target.coord(); zoom = position.zoom.toInt() }
                override fun onCameraChangeFinish(position: CameraPosition) { onCameraChange(position) }
            })
            map.setOnMapTouchListener { event ->
                if (event.actionMasked == MotionEvent.ACTION_DOWN) parent?.requestDisallowInterceptTouchEvent(true)
                if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) parent?.requestDisallowInterceptTouchEvent(false)
            }
            map.setOnMapClickListener { point ->
                if (editable) {
                    if (points.size >= 2000) Toast.makeText(context, "路线最多支持 2000 个点", Toast.LENGTH_SHORT).show()
                    else if (point.latitude in -85.0..85.0) { points.add(point.coord()); refreshRoute(); onChanged?.invoke() }
                }
            }
            map.setOnMapLongClickListener { point -> if (editable && point.latitude in -85.0..85.0) onLongPress?.invoke(point.coord()) }
            map.setOnPOIClickListener { poi ->
                val point = poi.coordinate
                if (editable && point != null && point.latitude in -85.0..85.0) onPoiClick?.invoke(poi.name ?: "地图地点", point.coord())
            }
            map.setOnMarkerClickListener { handle ->
                val index = handle.getObject() as? Int
                if (editable && index != null && index in points.indices) onPointClick?.invoke(index)
                true
            }
            map.setOnMarkerDragListener(object : AMap.OnMarkerDragListener {
                override fun onMarkerDragStart(handle: Marker) = Unit
                override fun onMarkerDrag(handle: Marker) {
                    val index = handle.getObject() as? Int ?: return
                    if (index !in points.indices) return
                    if (handle.position.latitude !in -85.0..85.0) { handle.position = points[index].latLng(); return }
                    points[index] = handle.position.coord(); updateLines()
                }
                override fun onMarkerDragEnd(handle: Marker) { onMarkerDrag(handle); previousPoints = points.toList(); onChanged?.invoke() }
            })
            map.setOnMapLoadedListener {
                removeCallbacks(loadTimeout); message?.visibility = View.GONE
                if (pendingFit) fitRoute()
            }
            map.moveCamera(CameraUpdateFactory.newLatLngZoom(center.latLng(), zoom.toFloat()))
            val loading = context.tv("高德地图加载中…", 12f, Palette.muted).apply {
                setPadding(context.dp(8), context.dp(4), context.dp(8), context.dp(4)); setBackgroundColor(Color.WHITE)
            }
            message = loading; addView(loading, LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.END).apply { bottomMargin = context.dp(30) })
            postDelayed(loadTimeout, 20000)
            refreshRoute(); renderPosition()
            if (resumed) view.onResume()
            if (pendingFit) post { fitRoute() }
        } catch (e: Throwable) {
            // Unsupported native ABIs must not prevent use of the rest of the application.
            nativeMap = null; nativeView?.let { runCatching { it.onDestroy() } }; nativeView = null
            removeAllViews(); addView(context.tv("高德地图初始化失败，请检查设备兼容性和地图设置。\n${e.javaClass.simpleName}", 14f, Palette.error).apply { setPadding(context.dp(16), context.dp(16), context.dp(16), context.dp(16)) })
            Graph.log.record("高德地图初始化失败：${e.javaClass.simpleName}")
        }
    }
    fun resumeMap() { resumed = true; nativeView?.onResume() }
    fun pauseMap() { resumed = false; nativeView?.onPause() }
    fun restoreNativeState(state: Bundle?) { pendingState = state }
    fun saveMapState(out: Bundle) { nativeView?.onSaveInstanceState(out) }
    fun destroyMap() {
        if (released) return
        released = true; removeCallbacks(loadTimeout)
        nativeView?.let { runCatching { it.onPause() }; runCatching { it.onDestroy() } }
        nativeView = null; nativeMap = null; handles.clear(); positionMarker = null; whiteLine = null; blueLine = null
    }
    fun setPoints(value: List<Coord>) { points.clear(); points.addAll(value); refreshRoute() }
    fun centerOn(value: Coord) { center = value; nativeMap?.moveCamera(CameraUpdateFactory.newLatLngZoom(value.latLng(), zoom.toFloat())) }
    fun zoomBy(delta: Int) { zoom = (zoom + delta).coerceIn(3, 20); nativeMap?.moveCamera(CameraUpdateFactory.zoomTo(zoom.toFloat())) }
    fun restoreCamera(value: Coord, level: Int) { center = value; zoom = level.coerceIn(3, 20); centerOn(value) }
    fun selectLayer(value: MapLayer) {
        layer = value; Graph.store.putString("mapLayer", value.name)
        nativeMap?.mapType = if (value == MapLayer.SATELLITE) AMap.MAP_TYPE_SATELLITE else AMap.MAP_TYPE_NORMAL
        onLayerChanged?.invoke()
    }
    fun fitRoute() {
        if (points.isEmpty()) return
        pendingFit = nativeMap == null || width == 0 || height == 0
        if (points.size == 1) { center = points.first(); zoom = 18; centerOn(center); return }
        val map = nativeMap ?: return
        if (width == 0 || height == 0) return
        val bounds = LatLngBounds.builder().apply { points.forEach { include(it.latLng()) } }.build()
        map.moveCamera(CameraUpdateFactory.newLatLngBounds(bounds, width, height, context.dp(60).coerceAtMost(minOf(width, height) / 4)))
        pendingFit = false
    }
    fun refreshRoute() {
        val map = nativeMap ?: return
        updateLines()
        if (previousPoints == points && lastEditable == editable) return
        handles.forEach { it.remove() }; handles.clear()
        points.forEachIndexed { i, point ->
            if (editable || i == 0 || !closedPreview && i == points.lastIndex) {
                val handle = map.addMarker(MarkerOptions().position(point.latLng()).anchor(.5f, .5f).icon(if (i == 0) startIcon else pointIcon).draggable(editable).zIndex(5f))
                handle.setObject(i); handles.add(handle)
            }
        }
        previousPoints = points.toList(); lastEditable = editable
    }
    private fun updateLines() {
        val map = nativeMap ?: return
        val linePoints = points.map { it.latLng() }.toMutableList()
        if (linePoints.size > 1 && closedPreview) linePoints.add(linePoints.first())
        if (linePoints.size < 2) { whiteLine?.remove(); blueLine?.remove(); whiteLine = null; blueLine = null; return }
        if (whiteLine == null) whiteLine = map.addPolyline(PolylineOptions().addAll(linePoints).color(Color.WHITE).width(7 * density).zIndex(2f)) else whiteLine?.points = linePoints
        if (blueLine == null) blueLine = map.addPolyline(PolylineOptions().addAll(linePoints).color(Palette.primary).width(3.5f * density).zIndex(3f)) else blueLine?.points = linePoints
    }
    private fun renderPosition() {
        val map = nativeMap ?: return
        val value = marker
        if (value == null) { positionMarker?.remove(); positionMarker = null; return }
        if (positionMarker == null) positionMarker = map.addMarker(MarkerOptions().position(value.latLng()).anchor(.5f, .5f).icon(positionIcon).zIndex(10f)) else positionMarker?.position = value.latLng()
    }
    private fun dotIcon(big: Boolean, origin: Boolean): BitmapDescriptor {
        val size = context.dp(if (big) 28 else 14); val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val c = Canvas(bitmap); val p = Paint(Paint.ANTI_ALIAS_FLAG); val r = size / 2f
        p.color = Color.WHITE; c.drawCircle(r, r, r - density, p)
        p.color = Palette.primary; c.drawCircle(r, r, r - 3 * density, p)
        if (origin) { p.color = Color.WHITE; p.textSize = 11 * density; p.textAlign = Paint.Align.CENTER; c.drawText("起", r, r - (p.ascent() + p.descent()) / 2, p) }
        return BitmapDescriptorFactory.fromBitmap(bitmap)
    }
    private fun Coord.latLng() = LatLng(lat, lng)
    private fun LatLng.coord() = Coord(latitude, longitude)
}
