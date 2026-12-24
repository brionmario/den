package com.brionmario.den.ui

import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecUtil
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * The player's audio output, which can stop sending sound to the speaker as it is.
 *
 * Dolby and DTS sound normally goes to the TV or soundbar undecoded, and sound sent
 * that way can't be played faster or slower, nor changed by night mode. While [decode] is
 * on, any such sound the TV has a decoder for is decoded here instead, so both work.
 * The audio renderer decides when it starts, so the player restarts it after a change.
 */
@UnstableApi
internal class SpeedAudioSink(sink: AudioSink) : ForwardingAudioSink(sink) {
    @Volatile var decode = false

    private val _asItIs = MutableStateFlow(false)
    /** The sound playing now goes to the speaker undecoded. */
    val asItIs: StateFlow<Boolean> = _asItIs.asStateFlow()

    private val decoders = ConcurrentHashMap<String, Boolean>()

    private fun decodeHere(format: Format): Boolean {
        val mime = format.sampleMimeType ?: return false
        if (!decode || mime == MimeTypes.AUDIO_RAW) return false
        return decoders.getOrPut(mime) {
            runCatching { MediaCodecUtil.getDecoderInfos(mime, false, false).isNotEmpty() }.getOrDefault(false)
        }
    }

    override fun configure(inputFormat: Format, specifiedBufferSize: Int, outputChannels: IntArray?) {
        super.configure(inputFormat, specifiedBufferSize, outputChannels)
        _asItIs.value = inputFormat.sampleMimeType != MimeTypes.AUDIO_RAW
    }

    override fun supportsFormat(format: Format): Boolean = !decodeHere(format) && super.supportsFormat(format)

    override fun getFormatSupport(format: Format): Int =
        if (decodeHere(format)) AudioSink.SINK_FORMAT_UNSUPPORTED else super.getFormatSupport(format)
}
