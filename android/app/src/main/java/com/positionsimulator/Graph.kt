package com.positionsimulator

import android.app.Application
import android.content.Context
import com.positionsimulator.core.CampusRunEngine
import com.positionsimulator.core.DiagnosticsLog
import com.positionsimulator.core.MotionSimulator
import com.positionsimulator.data.ConfigStore
import com.positionsimulator.data.AppRepository
import com.positionsimulator.location.MockLocationController

object Graph {
    lateinit var app: Application
    lateinit var store: ConfigStore
    lateinit var repository: AppRepository
    lateinit var engine: CampusRunEngine
    lateinit var motion: MotionSimulator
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
            motion.enabled = store.getString("motionEnabled", "false").toBoolean()
            motion.profile = store.getString("motionProfile", "0")?.toIntOrNull()?.coerceIn(0, 3) ?: 0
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
