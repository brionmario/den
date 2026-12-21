package com.brionmario.den.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReconnectTest {
    @Test fun aLostConnectionIsTriedAFewTimesFurtherApart() {
        assertEquals(listOf(1_000L, 3_000L, 6_000L), (0..2).map { Reconnect.waitMs(connection = true, tried = it) })
        assertNull(Reconnect.waitMs(connection = true, tried = 3))
    }

    @Test fun otherFailuresAreNotTriedAgain() {
        assertNull(Reconnect.waitMs(connection = false, tried = 0))
    }
}
