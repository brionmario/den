package com.brionmario.den.player

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ForwardingRenderer
import androidx.media3.exoplayer.Renderer

/** How far the subtitles are moved, set on the screen's thread and read on the player's. */
class SubtitleDelay {
    /** Later when above 0, earlier when below. */
    @Volatile var ms: Int = 0
}

/** Media3's subtitle renderers, each told a time that is [delay] away from the video's, so its lines come later or earlier. */
@OptIn(UnstableApi::class)
fun MutableList<Renderer>.moveSubtitles(delay: SubtitleDelay) {
    replaceAll { if (it.trackType == C.TRACK_TYPE_TEXT) SubtitleRenderer(it, delay) else it }
}

@UnstableApi
internal class SubtitleRenderer(renderer: Renderer, private val delay: SubtitleDelay) : ForwardingRenderer(renderer) {
    private val delayUs get() = delay.ms * 1_000L

    override fun render(positionUs: Long, elapsedRealtimeUs: Long) = super.render(positionUs - delayUs, elapsedRealtimeUs)

    override fun getDurationToProgressUs(positionUs: Long, elapsedRealtimeUs: Long): Long =
        super.getDurationToProgressUs(positionUs - delayUs, elapsedRealtimeUs)

    /** Lines moved past the end of the video don't keep it from ending. */
    override fun isEnded(): Boolean = super.isEnded() || delay.ms > 0 && hasReadStreamToEnd()
}
