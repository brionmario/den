package com.brionmario.den.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PictureTest {
    @Test fun aWidePictureFillsTheHeight() {
        assertEquals(2400 to 1000, Picture.filling(1600, 1000, 2.4f))
    }

    @Test fun aNarrowPictureFillsTheWidth() {
        assertEquals(2000 to 1500, Picture.filling(2000, 900, 4 / 3f))
    }

    @Test fun theSameShapeStaysAsItIs() {
        assertEquals(1920 to 1080, Picture.filling(1920, 1080, 16 / 9f))
    }

    @Test fun barsOnlyWhereTheShapesDiffer() {
        assertTrue(Picture.leavesBars(1920, 1080, 2.39f))
        assertTrue(Picture.leavesBars(1920, 1080, 1.85f))
        assertTrue(Picture.leavesBars(2400, 1080, 16 / 9f))
        assertFalse(Picture.leavesBars(1920, 1080, 16 / 9f))
        assertFalse("almost the same", Picture.leavesBars(1920, 1080, 1.79f))
    }

    @Test fun noBarsBeforeTheShapeIsKnown() {
        assertFalse(Picture.leavesBars(1920, 1080, null))
        assertFalse(Picture.leavesBars(0, 0, 2.39f))
        assertFalse(Picture.leavesBars(1920, 1080, 0f))
    }
}
