package com.brionmario.den.core

import kotlin.math.abs
import kotlin.math.roundToInt

/** How a picture with the shape [aspect] (its width over its height) sits on a screen of another shape. */
object Picture {
    /** Below this difference the bars are too thin to be worth a button. */
    private const val SAME = 0.02f

    /** The size that fills the whole screen, with what doesn't fit past its edges. */
    fun filling(width: Int, height: Int, aspect: Float): Pair<Int, Int> =
        if (aspect * height >= width) (height * aspect).roundToInt() to height else width to (width / aspect).roundToInt()

    /** Whether the whole picture leaves black bars, so that filling the screen changes something. */
    fun leavesBars(width: Int, height: Int, aspect: Float?): Boolean =
        aspect != null && aspect > 0 && width > 0 && height > 0 && abs(aspect * height / width - 1) > SAME
}
