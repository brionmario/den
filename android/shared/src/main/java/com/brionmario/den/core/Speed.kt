package com.brionmario.den.core

import java.math.BigDecimal
import kotlin.math.roundToInt

/** Playback speed in steps of 0.05, from 0.25× to 2×, as on YouTube. */
object Speed {
    const val MIN = 0.25f
    const val MAX = 2f
    /** The quick choices under the stepper. */
    val choices = listOf(0.5f, 1f, 1.25f, 1.5f, 2f)

    /** [speed] moved by [steps] of 0.05, kept in range and on the 0.05 grid. */
    fun step(speed: Float, steps: Int): Float =
        ((speed * 20).roundToInt() + steps).coerceIn((MIN * 20).roundToInt(), (MAX * 20).roundToInt()) / 20f

    /** "Normal" at 1×, otherwise "1.05×", with no trailing zeros. */
    fun label(speed: Float): String {
        val hundredths = (speed * 100).roundToInt()
        return if (hundredths == 100) "Normal" else BigDecimal(hundredths).movePointLeft(2).stripTrailingZeros().toPlainString() + "×"
    }
}
