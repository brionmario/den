package com.brionmario.den.core

import org.junit.Assert.assertEquals
import org.junit.Test

class SpeedTest {
    @Test fun stepsByFiveHundredths() {
        assertEquals(1.05f, Speed.step(1f, 1), 0f)
        assertEquals(0.95f, Speed.step(1f, -1), 0f)
        // Twenty steps up from Normal land exactly on 2×, with no float drift.
        var s = 1f
        repeat(20) { s = Speed.step(s, 1) }
        assertEquals(2f, s, 0f)
    }

    @Test fun staysInRange() {
        assertEquals(Speed.MAX, Speed.step(2f, 1), 0f)
        assertEquals(Speed.MIN, Speed.step(0.25f, -1), 0f)
    }

    @Test fun labels() {
        assertEquals("Normal", Speed.label(1f))
        assertEquals("1.05×", Speed.label(Speed.step(1f, 1)))
        assertEquals("1.5×", Speed.label(1.5f))
        assertEquals("2×", Speed.label(2f))
        assertEquals("0.25×", Speed.label(0.25f))
    }
}
