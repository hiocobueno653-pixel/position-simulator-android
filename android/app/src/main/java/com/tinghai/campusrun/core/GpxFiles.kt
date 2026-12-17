package com.tinghai.campusrun.core

import java.io.StringReader
import java.util.Locale
import javax.xml.parsers.DocumentBuilderFactory
import org.xml.sax.InputSource

object GpxFiles {
    fun read(xml: String): Pair<String, List<Coord>> {
        require(!xml.contains("<!DOCTYPE", true) && !xml.contains("<!ENTITY", true)) { "不支持包含外部实体的 GPX" }
        val factory = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true; isExpandEntityReferences = false }
        val document = factory.newDocumentBuilder().parse(InputSource(StringReader(xml)))
        require(document.documentElement.localName == "gpx" || document.documentElement.nodeName == "gpx") { "请选择有效的 GPX 文件" }
        var nodes = document.getElementsByTagNameNS("*", "trkpt")
        if (nodes.length == 0) nodes = document.getElementsByTagNameNS("*", "rtept")
        require(nodes.length in 1..2000) { "GPX 需要 1–2000 个路线点" }
        val points = (0 until nodes.length).map { i ->
            val p = nodes.item(i) as org.w3c.dom.Element
            val lat = p.getAttribute("lat").toDouble(); val lng = p.getAttribute("lon").toDouble()
            require(lat.isFinite() && lng.isFinite() && lat in -85.0..85.0 && lng in -180.0..180.0) { "GPX 包含无效坐标" }
            Geo.wgsToGCJ(Coord(lat, lng))
        }
        val names = document.getElementsByTagNameNS("*", "name")
        val name = if (names.length > 0) names.item(0).textContent.take(48) else "导入的路线"
        return name to points
    }
    fun write(name: String, points: List<Coord>): String {
        fun escape(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")
        val track = points.joinToString("\n") { val w = Geo.gcjToWGS(it); "<trkpt lat=\"%.8f\" lon=\"%.8f\"/>".format(Locale.US, w.lat, w.lng) }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"PositionSimulator\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><name>${escape(name)}</name><trkseg>\n$track\n</trkseg></trk></gpx>"
    }
}
