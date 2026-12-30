package com.wayspace.maps

import android.app.Activity
import android.graphics.*
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import com.amap.api.maps.*
import com.amap.api.maps.model.*
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView

/** Real native AMap TextureMapView embedded in Flutter; all coordinates are GCJ-02. */
class AmapPlatformView(
    private val activity: Activity, messenger: BinaryMessenger, id: Int,
    access: AmapAccess, initial: Map<*, *>, private val onDisposed: (AmapPlatformView) -> Unit
) : PlatformView {
    private val root = FrameLayout(activity)
    private val channel = MethodChannel(messenger, "position_simulator/amap/$id")
    private var view: TextureMapView? = null
    private var map: AMap? = null
    private var disposed = false
    private var fitOnLoad = initial["fit"] != false
    private var points: List<LatLng> = emptyList()
    private var closed = true
    private var editable = false
    private var line: Polyline? = null
    private var casing: Polyline? = null
    private var current: Marker? = null
    private val handles = ArrayList<Marker>()
    private val density get() = activity.resources.displayMetrics.density

    init {
        root.contentDescription = "高德真实地图"
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "update" -> { update(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()); result.success(true) }
                    "fit" -> { fitOnLoad=true;fit(); result.success(true) }
                    "center" -> {fitOnLoad=false;map?.moveCamera(CameraUpdateFactory.newLatLngZoom(coord(call.arguments)!!, 17f)); result.success(true) }
                    "zoom" -> { map?.animateCamera(CameraUpdateFactory.zoomBy((call.arguments as Number).toFloat())); result.success(true) }
                    else -> result.notImplemented()
                }
            } catch (_: Throwable) { result.error("MAP_VIEW", "地图操作失败，请重新进入地图", null) }
        }
        try {
            access.initialize()
            val native = TextureMapView(activity); view = native
            root.addView(native, FrameLayout.LayoutParams(-1, -1)); native.onCreate(null)
            val m = native.map; map = m
            m.uiSettings.apply {
                isZoomControlsEnabled = false; isScaleControlsEnabled = true
                isRotateGesturesEnabled = false; isTiltGesturesEnabled = false
            }
            m.isMyLocationEnabled = false
            m.moveCamera(CameraUpdateFactory.newLatLngZoom(coord(initial["center"]) ?: LatLng(31.2284737, 121.4782241), 15f))
            m.setOnMapClickListener { if (editable) event("tap", it) }
            m.setOnMapLongClickListener { if (editable) event("longPress", it) }
            m.setOnPOIClickListener { if (editable) event("poi", it.coordinate, mapOf("name" to (it.name ?: "地图地点"))) }
            m.setOnMarkerClickListener { marker ->
                val index = marker.getObject() as? Int
                if (editable && index != null) channel.invokeMethod("point", mapOf("index" to index))
                true
            }
            m.setOnMarkerDragListener(object : AMap.OnMarkerDragListener {
                override fun onMarkerDragStart(marker: Marker) = Unit
                override fun onMarkerDrag(marker: Marker) = Unit
                override fun onMarkerDragEnd(marker: Marker) {
                    val index = marker.getObject() as? Int ?: return
                    event("move", marker.position, mapOf("index" to index))
                }
            })
            m.setOnCameraChangeListener(object : AMap.OnCameraChangeListener {
                override fun onCameraChange(position: CameraPosition) = Unit
                override fun onCameraChangeFinish(position: CameraPosition) { event("camera", position.target) }
            })
            m.setOnMapLoadedListener {root.post{if(fitOnLoad) fit()}; channel.invokeMethod("loaded", null) }
            update(initial)
            native.onResume()
            root.post { if (initial["fit"] != false) fit() }
        } catch (_: Throwable) {
            view?.let { runCatching { it.onDestroy() } }; view = null; map = null
            root.removeAllViews()
            root.addView(TextView(activity).apply { text = "高德地图初始化失败，请检查地图设置、网络及设备兼容性"; setPadding(24,24,24,24) })
            // 创建过程早于 Flutter 侧注册回调，延后一帧通知，让界面显示与原生占位一致的错误提示。
            root.post { if (!disposed) runCatching { channel.invokeMethod("error", "高德地图初始化失败，请检查地图设置、网络及设备兼容性") } }
        }
    }
    private fun coord(value: Any?): LatLng? {
        val pair = value as? Map<*, *> ?: return null
        val lat = (pair["lat"] as? Number)?.toDouble() ?: return null
        val lng = (pair["lng"] as? Number)?.toDouble() ?: return null
        require(lat.isFinite() && lng.isFinite() && lat in -85.0..85.0 && lng in -180.0..180.0) { "坐标无效" }
        return LatLng(lat, lng)
    }
    private fun event(name: String, value: LatLng?, extra: Map<String, Any> = emptyMap()) {
        if (disposed || value == null || value.latitude !in -85.0..85.0) return
        channel.invokeMethod(name, mapOf("lat" to value.latitude,"lng" to value.longitude) + extra)
    }
    private fun update(args: Map<*, *>) {
        val m = map ?: return
        if (args.containsKey("satellite")) m.mapType = if (args["satellite"] == true) AMap.MAP_TYPE_SATELLITE else AMap.MAP_TYPE_NORMAL
        if (args.containsKey("fit")) fitOnLoad = args["fit"] != false
        val nextEditable = args["editable"] as? Boolean ?: editable
        val nextClosed = args["closed"] as? Boolean ?: closed
        val nextPoints = (args["points"] as? List<*>)?.also { require(it.size <= 2000) }?.mapNotNull { coord(it) } ?: points
        var pointsChanged = false
        if (nextPoints != points || nextClosed != closed || nextEditable != editable) {
            pointsChanged = nextPoints != points
            points = nextPoints; closed = nextClosed; editable = nextEditable
            val positions = points.toMutableList().apply { if (closed && size > 1) add(first()) }
            line?.remove(); casing?.remove(); line = null; casing = null
            if (positions.size > 1) {
                casing = m.addPolyline(PolylineOptions().addAll(positions).color(Color.WHITE).width(7*density).zIndex(2f))
                line = m.addPolyline(PolylineOptions().addAll(positions).color(Color.rgb(0,106,245)).width(3.5f*density).zIndex(3f))
            }
            handles.forEach { it.remove() }; handles.clear()
            points.forEachIndexed { index, point ->
                if (editable || index == 0 || !closed && index == points.lastIndex) {
                    val marker = m.addMarker(MarkerOptions().position(point).icon(icon(index)).anchor(.5f,.5f).draggable(editable).zIndex(5f))
                    marker.setObject(index); handles.add(marker)
                }
            }
        }
        if (args.containsKey("position")) {
            val point = coord(args["position"])
            if (point == null) {current?.remove(); current = null}
            else if (current == null) current = m.addMarker(MarkerOptions().position(point).icon(icon(-1)).anchor(.5f,.5f).zIndex(8f))
            else current?.position = point
        }
        if (pointsChanged && fitOnLoad && points.isNotEmpty()) {
            root.post { if (!disposed && fitOnLoad) fit() }
        }
    }
    private fun icon(index: Int): BitmapDescriptor {
        val size=(if(index<=0) 28*density else 18*density).toInt()
        val bitmap=Bitmap.createBitmap(size,size,Bitmap.Config.ARGB_8888)
        val canvas=Canvas(bitmap); val p=Paint(Paint.ANTI_ALIAS_FLAG); val r=size/2f
        p.color=Color.WHITE; canvas.drawCircle(r,r,r,p)
        p.color=Color.rgb(0,106,245); canvas.drawCircle(r,r,r-2*density,p)
        if(index>=0) {p.color=Color.WHITE;p.textSize=11*density;p.textAlign=Paint.Align.CENTER;canvas.drawText(if(index==0) "起" else "${index+1}",r,r-(p.ascent()+p.descent())/2,p)}
        return BitmapDescriptorFactory.fromBitmap(bitmap)
    }
    private fun fit() {
        val m = map ?: return
        if (root.width == 0 || root.height == 0) {
            if (points.isNotEmpty() || current != null) {
                fitOnLoad = true
                root.post { if (!disposed && fitOnLoad) fit() }
            }
            return
        }
        if (points.isEmpty()) {
            current?.position?.let {
                m.moveCamera(CameraUpdateFactory.newLatLngZoom(it, 17f))
                fitOnLoad = false
            }
            return
        }
        if (points.size == 1) {
            m.moveCamera(CameraUpdateFactory.newLatLngZoom(points.first(), 17f))
        } else {
            m.moveCamera(
                CameraUpdateFactory.newLatLngBounds(
                    LatLngBounds.builder().apply { points.forEach { include(it) } }.build(),
                    root.width,
                    root.height,
                    (28 * density).toInt().coerceAtMost(minOf(root.width, root.height) / 4),
                ),
            )
        }
        fitOnLoad = false
    }
    fun resume() { if(!disposed) view?.onResume() }
    fun pause() { if(!disposed) view?.onPause() }
    override fun getView(): View = root
    override fun dispose() {
        if(disposed) return
        disposed=true; channel.setMethodCallHandler(null)
        view?.let { runCatching { it.onPause(); it.onDestroy() } }; view=null; map=null
        onDisposed(this)
    }
}
