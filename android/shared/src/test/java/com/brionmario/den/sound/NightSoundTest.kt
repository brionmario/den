package com.brionmario.den.sound

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.AudioProcessor.StreamMetadata
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

class NightSoundTest {
    private val rate = 48_000

    /** A tone in each channel, as loud as given in dB (its RMS), or silence for null. */
    private fun tone(seconds: Double, hz: Double, vararg db: Double?): ShortArray {
        val frames = (rate * seconds).toInt()
        return ShortArray(frames * db.size) { i ->
            val level = db[i % db.size] ?: return@ShortArray 0
            (sin(2 * PI * hz * (i / db.size) / rate) * 10.0.pow(level / 20) * sqrt(2.0) * 32767).toInt().coerceIn(-32768, 32767).toShort()
        }
    }

    /** How loud a channel is in its last half second. */
    private fun loud(samples: ShortArray, channels: Int, channel: Int): Double {
        val all = samples.indices.filter { it % channels == channel }.takeLast(rate / 2)
        return 10 * log10(all.sumOf { (samples[it] / 32768.0).pow(2) } / all.size)
    }

    private fun night(samples: ShortArray, channels: Int) = samples.copyOf().also { NightSound(rate, channels, on = true).process(it, it.size) }

    @Test fun quietSpeechIsLouderAndLoudScenesSofter() {
        val quiet = night(tone(3.0, 440.0, -35.0, -35.0), 2)
        val loud = night(tone(3.0, 440.0, -8.0, -8.0), 2)
        assertTrue(loud(quiet, 2, 0) > -35 + 5)
        assertTrue(loud(loud, 2, 0) < -8 - 5)
        assertTrue("quiet stays quieter than loud", loud(quiet, 2, 0) < loud(loud, 2, 0))
    }

    @Test fun theCentreIsLiftedAboveTheOthers() {
        val out = night(tone(2.0, 440.0, -35.0, -35.0, -35.0, null, -35.0, -35.0), 6)
        assertEquals(4.0, loud(out, 6, 2) - loud(out, 6, 0), 0.2)
        assertEquals(loud(out, 6, 0), loud(out, 6, 4), 0.1)
    }

    @Test fun fourChannelsHaveNoCentre() {
        val out = night(tone(2.0, 440.0, -35.0, -35.0, -35.0, -35.0), 4)
        assertEquals(loud(out, 4, 2), loud(out, 4, 3), 0.1)
    }

    @Test fun stereoLiftsTheVoicesRange() {
        fun gain(hz: Double) = loud(night(tone(2.0, hz, -40.0, -40.0), 2), 2, 0) + 40
        assertTrue(gain(2500.0) - gain(100.0) > 3)
    }

    @Test fun nothingMovesToAnotherSide() {
        val out = night(tone(3.0, 300.0, -10.0, -20.0), 2)
        // The lift of the voice is the same on both sides, and small this low.
        assertEquals(10.0, loud(out, 2, 0) - loud(out, 2, 1), 0.5)
    }

    @Test fun aSuddenBangIsNeverTooLoud() {
        for (channels in listOf(1, 2, 6)) {
            val quiet = Array<Double?>(channels) { -50.0 }
            val bang = Array<Double?>(channels) { -3.1 }
            val out = night(tone(1.0, 80.0, *quiet) + tone(1.0, 700.0, *bang), channels)
            assertTrue("$channels channels", out.maxOf { abs(it.toInt()) } <= 32768 * 10.0.pow(-1.0 / 20) + 1)
        }
    }

    @Test fun silenceStaysSilent() {
        assertTrue(night(ShortArray(rate * 2), 2).all { it.toInt() == 0 })
    }

    @Test fun switchingFadesAndEndsAsItWas() {
        val sound = NightSound(rate, 2, on = false)
        val one = tone(1.0, 200.0, -30.0, -30.0)
        val before = one.copyOf().also { sound.process(it, it.size) }
        assertArrayEquals(one, before)
        sound.on = true
        val turned = one.copyOf().also { sound.process(it, it.size) }
        val step = (2 until turned.size).maxOf { abs(turned[it] - turned[it - 2]) }
        assertTrue("no click", step < 200)
        sound.on = false
        one.copyOf().also { sound.process(it, it.size) }
        assertTrue(sound.idle)
        assertArrayEquals(one, one.copyOf().also { sound.process(it, it.size) })
    }

    @Test fun piecesSoundLikeTheWhole() {
        val all = tone(1.0, 440.0, -20.0, -12.0)
        val pieces = NightSound(rate, 2, on = true)
        val joined = all.toList().chunked(1000).flatMap { p -> p.toShortArray().also { pieces.process(it, it.size) }.toList() }
        assertArrayEquals(night(all, 2), joined.toShortArray())
    }

    private fun bytes(samples: ShortArray): ByteBuffer =
        ByteBuffer.allocateDirect(samples.size * 2).order(ByteOrder.nativeOrder()).also { it.asShortBuffer().put(samples) }

    private fun through(p: NightAudioProcessor, samples: ShortArray): ShortArray {
        val given = bytes(samples)
        p.queueInput(given)
        assertFalse(given.hasRemaining())
        val out = p.output
        return ShortArray(out.remaining() / 2).also { out.asShortBuffer().get(it) }
    }

    @Test fun thePlayersPartSwitchesWhilePlaying() {
        val p = NightAudioProcessor()
        val format = AudioFormat(rate, 2, C.ENCODING_PCM_16BIT)
        assertEquals(format, p.configure(format))
        assertTrue(p.isActive)
        p.flush(StreamMetadata.DEFAULT)
        val one = tone(1.0, 440.0, -35.0, -35.0)
        assertArrayEquals(one, through(p, one))
        p.on = true
        assertTrue(loud(through(p, one), 2, 0) > -30)
        // A seek keeps it on.
        p.flush(StreamMetadata.DEFAULT)
        assertTrue(loud(through(p, one), 2, 0) > -30)
        p.on = false
        through(p, one)
        assertArrayEquals(one, through(p, one))
    }

    @Test fun otherSoundGoesPastIt() {
        val p = NightAudioProcessor()
        p.configure(AudioFormat(rate, 2, C.ENCODING_PCM_FLOAT))
        assertFalse(p.isActive)
    }
}
