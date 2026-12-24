package com.brionmario.den.sound

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.AudioProcessor.StreamMetadata
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer

/** What the switch does, said the same in every place. */
const val NIGHT_MODE_HELP = "Softer loud scenes and clearer speech."

/**
 * [NightSound] in the player. It is always in the way, passing the sound on as it is while [on] is false,
 * so it can be switched while playing. The player asks it only about sound decoded on this device.
 */
@OptIn(UnstableApi::class)
class NightAudioProcessor : BaseAudioProcessor() {
    @Volatile var on = false
        set(value) {
            field = value
            sound?.on = value
        }

    @Volatile private var sound: NightSound? = null
    private var samples = ShortArray(0)

    // The player turns everything into 16 bits before this. Anything else goes past it.
    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat =
        if (inputAudioFormat.encoding == C.ENCODING_PCM_16BIT) inputAudioFormat else AudioFormat.NOT_SET

    override fun queueInput(inputBuffer: ByteBuffer) {
        val size = inputBuffer.remaining()
        if (size == 0) return
        val out = replaceOutputBuffer(size)
        val sound = sound
        if (sound == null || sound.idle) {
            out.put(inputBuffer)
        } else {
            val count = size / 2
            if (samples.size < count) samples = ShortArray(count)
            inputBuffer.asShortBuffer().get(samples, 0, count)
            sound.process(samples, count)
            out.asShortBuffer().put(samples, 0, count)
            inputBuffer.position(inputBuffer.limit())
            out.position(size)
        }
        out.flip()
    }

    override fun onFlush(streamMetadata: StreamMetadata) {
        val format = inputAudioFormat
        sound = if (format.encoding == C.ENCODING_PCM_16BIT) NightSound(format.sampleRate, format.channelCount, on) else null
        sound?.on = on  // Switched while it was being made.
    }

    override fun onReset() {
        sound = null
        samples = ShortArray(0)
    }
}
