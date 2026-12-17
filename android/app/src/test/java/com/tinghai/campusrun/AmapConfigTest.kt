package com.tinghai.campusrun

import com.tinghai.campusrun.core.AmapConfig
import org.junit.Assert.*
import org.junit.Test

class AmapConfigTest {
    @Test fun refusesWebUrlsWhitespaceAndMalformedKeys() {
        for (value in listOf("", "https://example.com", "a".repeat(31), "z".repeat(32), "a".repeat(32) + "\n")) assertFalse(AmapConfig.validKey(value))
        assertTrue(AmapConfig.validKey("a1B2".repeat(8)))
    }
    @Test fun authenticationQuotaAndNetworkFailuresAreActionable() {
        assertTrue(AmapConfig.searchError(1002).contains("Key"))
        assertTrue(AmapConfig.searchError(1008).contains("SHA1"))
        assertTrue(AmapConfig.searchError(1004).contains("额度"))
        assertTrue(AmapConfig.searchError(1802).contains("网络"))
        assertTrue(AmapConfig.searchError(9999).contains("9999"))
    }
}
