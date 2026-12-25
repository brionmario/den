package com.brionmario.den.core

import org.junit.Assert.assertEquals
import org.junit.Test

class SubtitleTimingTest {
    @Test fun movesByAQuarterOfASecond() {
        assertEquals(250, SubtitleTiming.move(0, 1))
        assertEquals(-250, SubtitleTiming.move(0, -1))
        assertEquals(0, SubtitleTiming.move(SubtitleTiming.move(0, 7), -7))
    }

    @Test fun staysInRange() {
        assertEquals(30_000, SubtitleTiming.move(30_000, 1))
        assertEquals(-30_000, SubtitleTiming.move(-29_900, -1))
    }

    @Test fun labels() {
        assertEquals("On time", SubtitleTiming.label(0))
        assertEquals("0.25 s later", SubtitleTiming.label(250))
        assertEquals("0.5 s earlier", SubtitleTiming.label(-500))
        assertEquals("10 s later", SubtitleTiming.label(10_000))
        assertEquals("1.25 s earlier", SubtitleTiming.label(-1_250))
    }
}
