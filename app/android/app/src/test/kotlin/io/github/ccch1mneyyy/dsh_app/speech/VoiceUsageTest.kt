package io.github.ccch1mneyyy.dsh_app.speech

import android.media.AudioAttributes
import org.junit.Assert.assertEquals
import org.junit.Test

class VoiceUsageTest {
    @Test fun onlyTheActiveEarpieceCallUsesVoiceVolume() {
        assertEquals(AudioAttributes.USAGE_VOICE_COMMUNICATION, voiceUsage(forCall = true, active = true, speaker = false))
        assertEquals(AudioAttributes.USAGE_MEDIA, voiceUsage(forCall = true, active = true, speaker = true))
        // A different reader, or an old sentence delivered after hangup, must stay on media.
        assertEquals(AudioAttributes.USAGE_MEDIA, voiceUsage(forCall = false, active = true, speaker = false))
        assertEquals(AudioAttributes.USAGE_MEDIA, voiceUsage(forCall = true, active = false, speaker = false))
        assertEquals(AudioAttributes.USAGE_MEDIA, voiceUsage(forCall = false, active = false, speaker = false))
    }
}
