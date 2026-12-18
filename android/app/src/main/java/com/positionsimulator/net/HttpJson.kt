package com.positionsimulator.net

import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL

/** 无第三方依赖的小 HTTP 客户端（Get/Post JSON），对应 iOS 的 NSURLSession 调用。 */
object HttpJson {
    data class Response(val code: Int, val body: String)

    fun request(url: String, method: String = "GET", json: JSONObject? = null,
                headers: Map<String, String> = emptyMap(), timeoutMs: Int = 12000): Response {
        val c = URL(url).openConnection() as HttpURLConnection
        c.requestMethod = method
        c.connectTimeout = timeoutMs
        c.readTimeout = timeoutMs
        c.useCaches = false
        c.setRequestProperty("Accept", "application/json")
        c.setRequestProperty("User-Agent", "PositionSimulator-Android/4.0.0 (com.positionsimulator)")
        for ((k, v) in headers) c.setRequestProperty(k, v)
        if (json != null) {
            c.doOutput = true
            c.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            c.outputStream.use { it.write(json.toString().toByteArray(Charsets.UTF_8)) }
        }
        val code = c.responseCode
        val stream = if (code in 200..299) c.inputStream else c.errorStream
        val body = stream?.use { BufferedReader(InputStreamReader(it, Charsets.UTF_8)).readText() } ?: ""
        c.disconnect()
        return Response(code, body)
    }
}
