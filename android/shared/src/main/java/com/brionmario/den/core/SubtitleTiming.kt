package com.brionmario.den.core

import java.math.BigDecimal

/**
 * How far subtitles are moved, in milliseconds: later when above 0, earlier when below.
 * In steps of a quarter of a second, up to 30 s. The rules and words are those of
 * SubtitleTiming.swift and subtitles.ts: change the three together.
 */
object SubtitleTiming {
    const val STEP_MS = 250
    const val MOST_MS = 30_000

    /** [ms] moved by [steps], kept in range. */
    fun move(ms: Int, steps: Int): Int = (ms + steps * STEP_MS).coerceIn(-MOST_MS, MOST_MS)

    /** "On time", "0.5 s later" or "1.25 s earlier". */
    fun label(ms: Int): String {
        if (ms == 0) return "On time"
        val seconds = BigDecimal(kotlin.math.abs(ms)).movePointLeft(3).stripTrailingZeros().toPlainString()
        return "$seconds s " + if (ms > 0) "later" else "earlier"
    }
}
