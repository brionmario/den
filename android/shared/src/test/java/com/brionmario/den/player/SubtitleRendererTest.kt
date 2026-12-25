package com.brionmario.den.player

import androidx.media3.common.C
import androidx.media3.exoplayer.Renderer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Proxy

class SubtitleRendererTest {
    private var rendered = -1L
    private var readToEnd = false

    private fun renderer(type: Int) = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(Renderer::class.java)) { _, method, args ->
        when (method.name) {
            "getTrackType" -> type
            "render" -> { rendered = args[0] as Long; null }
            "hasReadStreamToEnd" -> readToEnd
            "isEnded" -> false
            else -> throw UnsupportedOperationException(method.name)
        }
    } as Renderer

    @Test fun movesTheTimeOfSubtitlesOnly() {
        val sound = renderer(C.TRACK_TYPE_AUDIO)
        val delay = SubtitleDelay()
        val all = mutableListOf(sound, renderer(C.TRACK_TYPE_TEXT)).apply { moveSubtitles(delay) }
        assertSame(sound, all[0])
        all[1].render(10_000_000, 0)
        assertEquals(10_000_000, rendered)
        delay.ms = 1_500
        all[1].render(10_000_000, 0)
        assertEquals("a line of 8.5 s shows at 10 s", 8_500_000, rendered)
        delay.ms = -250
        all[1].render(10_000_000, 0)
        assertEquals(10_250_000, rendered)
    }

    @Test fun linesPastTheEndDontHoldTheVideo() {
        val delay = SubtitleDelay()
        val text = SubtitleRenderer(renderer(C.TRACK_TYPE_TEXT), delay)
        readToEnd = true
        assertFalse(text.isEnded)
        delay.ms = 5_000
        assertTrue(text.isEnded)
        readToEnd = false
        assertFalse(text.isEnded)
    }
}
