package io.github.ccch1mneyyy.dsh_app

import android.view.Surface
import org.junit.Assert.assertEquals
import org.junit.Test

class UiFrameRateTest {
    @Test fun activeUiRequestsAMinimumOnAndroid16AndLater() {
        assertEquals(Surface.FRAME_RATE_COMPATIBILITY_DEFAULT, uiFrameRateCompatibility(35, true))
        assertEquals(Surface.FRAME_RATE_COMPATIBILITY_AT_LEAST, uiFrameRateCompatibility(36, true))
        assertEquals(Surface.FRAME_RATE_COMPATIBILITY_AT_LEAST, uiFrameRateCompatibility(37, true))
    }

    @Test fun releasingTheVoteKeepsTheDefaultCompatibility() {
        assertEquals(Surface.FRAME_RATE_COMPATIBILITY_DEFAULT, uiFrameRateCompatibility(30, false))
        assertEquals(Surface.FRAME_RATE_COMPATIBILITY_DEFAULT, uiFrameRateCompatibility(36, false))
    }
}
