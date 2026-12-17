package com.tinghai.campusrun

import android.app.Application
import android.content.Context
import com.tinghai.campusrun.core.CampusRunEngine
import com.tinghai.campusrun.core.DiagnosticsLog
import com.tinghai.campusrun.core.MotionSimulator
import com.tinghai.campusrun.core.NfcSimulator
import com.tinghai.campusrun.data.ConfigStore
import com.tinghai.campusrun.data.AppRepository
import com.tinghai.campusrun.location.MockLocationController

object Graph {
    lateinit var app: Application
    lateinit var store: ConfigStore
    lateinit var repository: AppRepository
    lateinit var engine: CampusRunEngine
    lateinit var motion: MotionSimulator
    lateinit var nfc: NfcSimulator
    lateinit var log: DiagnosticsLog
    lateinit var mockLocation: MockLocationController
    @Volatile var initialized = false

    fun init(context: Context) {
        if (initialized) return
        synchronized(this) {
            if (initialized) return
            app = context.applicationContext as Application
            store = ConfigStore(app)
            repository = AppRepository(app)
            engine = CampusRunEngine()
            engine.loadConfig(store.loadConfig())
            val savedRoute = store.loadRoute()
            if (savedRoute.isNotEmpty()) {
                // Validate and rebuild the saved route in one operation.
                engine.replaceRoute(savedRoute)
                if (repository.routes().isEmpty()) {
                    runCatching { repository.saveRoute("已保存的路线", savedRoute) }
                        .onSuccess { repository.selectedId = it.id }
                        .onFailure { engine.clearRoute(); store.saveRoute(engine) }
                }
            }
            motion = MotionSimulator()
            nfc = NfcSimulator()
            motion.enabled = store.getString("motionEnabled", "false").toBoolean()
            motion.profile = store.getString("motionProfile", "0")?.toIntOrNull()?.coerceIn(0, 3) ?: 0
            nfc.enabled = store.getString("hceEnabled", "false").toBoolean()
            nfc.tagText = store.getString("tagText", "位置模拟 NFC") ?: "位置模拟 NFC"
            nfc.uriMode = store.getString("tagUriMode", "false").toBoolean()
            log = DiagnosticsLog(app)
            mockLocation = MockLocationController(app)
            mockLocation.clearStaleProviders()
            initialized = true
        }
    }
}

class App : Application() {
    override fun onCreate() {
        super.onCreate()
        Graph.init(this)
    }
}
