package com.example.piliplus

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt
import kotlin.math.tan

@UnstableApi
internal class TvPcmLeveler : BaseAudioProcessor() {
    data class Settings(
        val leveling: Boolean,
        val boost: Float,
        val multichannelDb: Int = 0,
        val measuredGain: Float? = null
    ) {
        val trim = 10.0.pow(multichannelDb.coerceIn(-6, 24) / 20.0).toFloat()
    }

    @Volatile
    var settings = Settings(false, 1f)
    private var applied = settings
    private var gain = 1f
    private var rampRemaining = 0
    private var target = 1f
    private var meter: LoudnessMeter? = null

    override fun onConfigure(input: AudioFormat): AudioFormat {
        return if (input.encoding == C.ENCODING_PCM_16BIT &&
            input.sampleRate > 0 && input.channelCount > 0
        ) input else AudioFormat.NOT_SET
    }

    override fun onFlush() {
        val format = inputAudioFormat
        // A seek flushes the sink. Keep the estimate for the same playback session.
        if (meter?.rate != format.sampleRate || meter?.channels != format.channelCount ||
            settings.leveling != applied.leveling || settings.measuredGain != applied.measuredGain
        ) meter = null
        applied = settings
        target = desiredGain()
        gain = target
        rampRemaining = 0
    }

    private fun desiredGain(): Float {
        if (!applied.leveling) return applied.boost
        val correction = applied.measuredGain ?: meter?.level ?: 1f
        val scale = if (inputAudioFormat.channelCount > 2) {
            correction.coerceIn(0.25f, MAX_LINKED_GAIN) * applied.trim
        } else {
            correction.coerceIn(0.25f, 2f)
        }
        return scale * applied.boost
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val current = settings
        if (current != applied) {
            if (current.leveling != applied.leveling || current.measuredGain != applied.measuredGain) {
                meter = null
            }
            applied = current
            gain = desiredGain()
            target = gain
            rampRemaining = 0
        }
        val output = replaceOutputBuffer(inputBuffer.remaining())
        if (!current.leveling && current.boost == 1f) {
            output.put(inputBuffer)
        } else {
            val format = inputAudioFormat
            if (current.leveling && current.measuredGain == null && meter == null) {
                meter = LoudnessMeter(format.sampleRate, format.channelCount)
            }
            val analysis = meter
            while (inputBuffer.remaining() >= format.bytesPerFrame) {
                val start = inputBuffer.position()
                if (analysis != null && !analysis.locked) {
                    analysis.measureFrame(inputBuffer)
                    inputBuffer.position(start)
                    if (analysis.locked) {
                        target = desiredGain()
                        rampRemaining = format.sampleRate
                    }
                }
                if (rampRemaining > 0) {
                    gain += (target - gain) / rampRemaining
                    rampRemaining--
                }
                // Limit only this sample instant. Never feed the peak back into the track gain.
                var frameGain = gain
                if (gain > 1f) {
                    var peak = 0
                    repeat(format.channelCount) { peak = maxOf(peak, abs(inputBuffer.short.toInt())) }
                    inputBuffer.position(start)
                    if (peak * gain > 32767f) frameGain = 32767f / peak
                }
                repeat(format.channelCount) {
                    output.putShort((inputBuffer.short * frameGain).roundToInt().coerceIn(-32768, 32767).toShort())
                }
            }
            output.put(inputBuffer)
        }
        output.flip()
    }
}

private const val MAX_LINKED_GAIN = 3.9810717f // +12 dB
private const val SILENCE_POWER = 0.00004

// One estimate from ten seconds of active audio, excluding silence and LFE.
internal class LoudnessMeter(val rate: Int, val channels: Int) {
    private val shelf = Biquad(rate, channels, true)
    private val highPass = Biquad(rate, channels, false)
    private val weights = DoubleArray(channels) { index ->
        when {
            channels in 6..8 && index == 3 -> 0.0 // LFE
            channels in 6..8 && index >= 4 -> 1.41
            channels == 5 && index >= 3 -> 1.41
            channels == 4 && index >= 2 -> 1.41
            else -> 1.0
        }
    }
    private val bucketFrames = (rate / 10).coerceAtLeast(1)
    private var frames = 0
    private var sum = 0.0
    private var totalPower = 0.0
    private var activeBuckets = 0
    val locked get() = activeBuckets >= 100
    var level = 1f
        private set

    fun measureFrame(input: ByteBuffer) {
        for (channel in 0 until channels) {
            val sample = input.short.toInt()
            if (weights[channel] == 0.0) continue
            val y = highPass.filter(channel, shelf.filter(channel, sample / 32768.0))
            sum += weights[channel] * y * y
        }
        if (++frames < bucketFrames) return
        val power = sum / frames
        sum = 0.0
        frames = 0
        if (power < SILENCE_POWER) return
        totalPower += power
        activeBuckets++
        // -18 LUFS including the K-weighting offset.
        if (locked) level = sqrt(0.01858 * activeBuckets / totalPower).toFloat()
    }

    private class Biquad(rate: Int, channels: Int, shelf: Boolean) {
        private val z1 = DoubleArray(channels)
        private val z2 = DoubleArray(channels)
        private val k = tan(Math.PI * (if (shelf) 1681.97445 else 38.13547) / rate.coerceAtLeast(8000))
        private val damping = k / (if (shelf) 0.70717524 else 0.50032704)
        private val norm = 1 + damping + k * k
        private val a1 = 2 * (k * k - 1) / norm
        private val a2 = (1 - damping + k * k) / norm
        private val b0 = if (shelf) (1.5848647 + 1.2587209 * damping + k * k) / norm else 1.0
        private val b1 = if (shelf) 2 * (k * k - 1.5848647) / norm else -2.0
        private val b2 = if (shelf) (1.5848647 - 1.2587209 * damping + k * k) / norm else 1.0

        fun filter(c: Int, x: Double): Double {
            val y = b0 * x + z1[c]
            z1[c] = b1 * x - a1 * y + z2[c]
            z2[c] = b2 * x - a2 * y
            return y
        }
    }
}
