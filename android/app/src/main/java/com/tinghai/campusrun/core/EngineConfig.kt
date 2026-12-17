package com.tinghai.campusrun.core

/**
 * THCampusRun.config.v1 的字段（与 iOS 版 NSUserDefaults 的键名保持一致）。
 */
data class EngineConfig(
    var speed: Double = 2.49,
    var cadence: Double = 170.0,
    var loopCount: Int = 1,
    var hideNfc: Boolean = false,
    var fusionEnabled: Boolean = true,
    var checkpointEnabled: Boolean = true,
    var fixedMode: Boolean = false,
    var closedRoute: Boolean = true,
    var jitterMeters: Double = 0.0,
    var altitudeMeters: Double = 8.0,
    var accuracyMeters: Double = 5.0,
    var motionEnabled: Boolean = false,
    var motionProfile: Int = 0,
    var nfcMode: Int = 0,
    var tagText: String = "CAMPUS-RUN"
)

object CampusRunConstants {
    const val VERSION = "4.1.0"
    const val CONFIG_KEY = "THCampusRun.config.v1"
    const val BALL_POS_KEY = "THCampusRun.ballPos"
    const val PANEL_FRAME_KEY = "THCampusRun.panelFrame"
    const val NFC_KEY = "THCampusRun.nfc.v1"
    const val MOTION_KEY = "THCampusRun.motion.v1"
    const val DEFAULT_CENTER_LAT = 31.230416
    const val DEFAULT_CENTER_LNG = 121.473701
    const val MIN_ROUTE_LENGTH = 30.0
    const val DEFAULT_ROUTE_POINTS = 36
    const val HIST_CAP = 14400

}
