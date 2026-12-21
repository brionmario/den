package com.brionmario.den.model

/**
 * After the connection drops in the middle of a video, the player tries again from the same
 * place a few times, a little longer apart each time, before it says playback failed.
 */
object Reconnect {
    private val WAITS_MS = longArrayOf(1_000, 3_000, 6_000)

    /**
     * How long to wait before trying again after [tried] tries in a row, or null when it is
     * time to say it failed. Only a lost [connection] is tried again: a link that has
     * expired or a file that can't be decoded would fail the same way.
     */
    fun waitMs(connection: Boolean, tried: Int): Long? = if (connection && tried >= 0) WAITS_MS.getOrNull(tried) else null
}
