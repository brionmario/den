package com.brionmario.den.sound

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Night mode's sound: speech is lifted, loud scenes are turned down and quiet ones up a little.
 *
 * Speech is the centre channel when there is one; else the voice's own range, in what both sides
 * share. One gain is used for every channel, so nothing moves to another side. It adds no delay, so
 * lips stay in step. Samples are 16 bits, one frame after another. Not for more than one thread,
 * but for [on].
 */
class NightSound(sampleRate: Int, private val channels: Int, on: Boolean) {
    @Volatile var on: Boolean = on

    // Where Android puts the centre: front left, front right, centre. Four channels are two in front and two behind.
    private val centre = if (channels == 3 || channels >= 5) 2 else -1
    private val voice = if (centre < 0) VoiceLift(sampleRate) else null

    private val hear = step(sampleRate, 0.010)
    private val down = step(sampleRate, 0.008)
    private val up = step(sampleRate, 0.400)
    private val recover = step(sampleRate, 0.100)
    private val fade = 1f / (sampleRate * 0.050f)

    private val frame = FloatArray(channels)
    private var power = 0f
    private var gain = 1f
    private var wanted = 1f
    private var limit = 1f
    private var untilNext = 0
    /** How much of the sound is night mode's: it fades in and out, so switching doesn't click. */
    private var mix = 0f

    init { reset() }

    /** Afresh, as after a seek. */
    fun reset() {
        forget()
        mix = if (on) 1f else 0f
    }

    private fun forget() {
        power = START_POWER
        wanted = gainFor(power)
        gain = wanted
        limit = 1f
        untilNext = 0
        voice?.reset()
    }

    /** Off, and faded out: the sound may be passed on as it is. */
    val idle: Boolean get() = !on && mix == 0f

    /** Changes [count] samples from the start of [samples], which are whole frames. */
    fun process(samples: ShortArray, count: Int) {
        if (idle) return
        val target = if (on) 1f else 0f
        var at = 0
        while (at + channels <= count) {
            for (c in 0 until channels) frame[c] = samples[at + c] / FULL
            if (centre >= 0) frame[centre] *= SPEECH
            else voice?.let {
                val right = if (channels > 1) 1 else 0
                val lift = it.lift((frame[0] + frame[right]) / 2)
                frame[0] += lift
                if (right != 0) frame[right] += lift
            }

            var peak = 0f
            for (c in 0 until channels) peak = max(peak, abs(frame[c]))
            power += hear * (peak * peak - power)
            if (untilNext-- <= 0) {
                untilNext = EVERY - 1
                wanted = gainFor(power)
            }
            gain += (if (wanted < gain) down else up) * (wanted - gain)

            // Down at once for a peak that would be too much, and slowly back.
            limit += recover * (1f - limit)
            if (peak * gain * limit > CEILING) limit = CEILING / (peak * gain)

            mix = if (mix < target) min(target, mix + fade) else max(target, mix - fade)
            for (c in 0 until channels) {
                val dry = samples[at + c].toFloat()
                val wet = frame[c] * gain * limit * FULL
                samples[at + c] = (dry + mix * (wet - dry)).roundToInt().coerceIn(-32768, 32767).toShort()
            }
            at += channels
        }
        if (idle) forget()  // Nothing from before is heard when it is turned on again.
    }

    private companion object {
        const val FULL = 32768f
        /** The gain is worked out once in this many frames, and moved towards on each. */
        const val EVERY = 16
        const val THRESHOLD_DB = -30f
        const val RATIO = 3f
        const val LIFT_DB = 8f
        val SPEECH = 10f.pow(4f / 20)
        val CEILING = 10f.pow(-1f / 20)
        /** About as loud as speech, so a video doesn't begin with a jump. */
        val START_POWER = 10f.pow(-27f / 10)

        fun step(rate: Int, seconds: Double) = (1 - exp(-1 / (rate * seconds))).toFloat()

        fun gainFor(power: Float): Float {
            val over = max(0f, 10 * log10(max(power, 1e-10f)) - THRESHOLD_DB)
            return 10f.pow((LIFT_DB - over * (1 - 1 / RATIO)) / 20)
        }
    }
}

/** What to add to a sound to lift the range that makes speech clear, around 2.5 kHz (a peaking filter). */
private class VoiceLift(sampleRate: Int) {
    private val b0: Float
    private val b1: Float
    private val b2: Float
    private val a2: Float
    private var x1 = 0f
    private var x2 = 0f
    private var y1 = 0f
    private var y2 = 0f

    init {
        val a = 10.0.pow(4.0 / 40)
        // Below half the sample rate, which is as high as a sound of few samples goes.
        val w = 2 * PI * min(2500.0, sampleRate * 0.4) / sampleRate
        val alpha = sin(w) / (2 * 0.8)
        val a0 = 1 + alpha / a
        b0 = ((1 + alpha * a) / a0).toFloat()
        b1 = (-2 * cos(w) / a0).toFloat()
        b2 = ((1 - alpha * a) / a0).toFloat()
        a2 = ((1 - alpha / a) / a0).toFloat()
    }

    fun reset() { x1 = 0f; x2 = 0f; y1 = 0f; y2 = 0f }

    fun lift(x: Float): Float {
        val y = b0 * x + b1 * x1 + b2 * x2 - b1 * y1 - a2 * y2
        x2 = x1; x1 = x
        y2 = y1; y1 = if (abs(y) < 1e-15f) 0f else y  // Numbers this small are slow on some phones.
        return y - x
    }
}
