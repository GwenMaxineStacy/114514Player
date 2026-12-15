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
    data class Settings(val leveling: Boolean, val boost: Float, val multichannelDb: Int = 0) {
        val trim = 10.0.pow(multichannelDb.coerceIn(-6, 24) / 20.0).toFloat()
    }

    @Volatile
    var settings = Settings(false, 1f)
    private var applied = settings
    private var gain = 1f
    private var meter: LoudnessMeter? = null

    override fun onConfigure(input: AudioFormat): AudioFormat {
        return if (input.encoding == C.ENCODING_PCM_16BIT &&
            input.sampleRate > 0 && input.channelCount > 0
        ) input else AudioFormat.NOT_SET
    }

    override fun onFlush() {
        meter = null
        applied = settings
        gain = applied.boost
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val current = settings
        if (current !== applied) {
            gain = if (current.leveling == applied.leveling) {
                gain * current.boost / applied.boost
            } else {
                current.boost
            }
            if (current.leveling != applied.leveling) meter = null
            applied = current
        }
        val output = replaceOutputBuffer(inputBuffer.remaining())
        if (!current.leveling && current.boost == 1f) {
            output.put(inputBuffer)
        } else {
            val frameBytes = inputAudioFormat.bytesPerFrame
            val blockFrames = (inputAudioFormat.sampleRate / 100).coerceAtLeast(1)
            while (inputBuffer.remaining() >= frameBytes) {
                val frames = minOf(blockFrames, inputBuffer.remaining() / frameBytes)
                processBlock(inputBuffer, output, frames)
            }
            output.put(inputBuffer)
        }
        output.flip()
    }

    private fun processBlock(input: ByteBuffer, output: ByteBuffer, frames: Int) {
        val channels = inputAudioFormat.channelCount
        val samples = frames * channels
        val start = input.position()
        val analysis = if (applied.leveling) {
            meter ?: LoudnessMeter(inputAudioFormat.sampleRate, channels).also { meter = it }
        } else null
        var peak = 0
        if (analysis != null) {
            peak = analysis.measure(input, frames)
        } else {
            repeat(samples) { peak = maxOf(peak, abs(input.short.toInt())) }
        }
        input.position(start)
        val linked = analysis != null && channels > 2
        val automatic = when {
            analysis == null -> 1f
            // Limit automatic correction before applying the user's trim.
            // The block peak ceiling below still protects all channels.
            linked -> analysis.level.coerceAtMost(MAX_LINKED_GAIN) * applied.trim
            else -> analysis.level
        }
        val target = automatic * applied.boost
        val time = when {
            target < gain -> ATTACK_SECONDS
            linked && gain < 1f -> 0.35f
            else -> RELEASE_SECONDS
        }
        val duration = frames.toFloat() / inputAudioFormat.sampleRate
        val ceiling = (if (analysis != null) 32000f else 32767f) / peak.coerceAtLeast(1)
        gain = minOf(gain, ceiling)
        val next = minOf(ceiling, gain + (target - gain) * duration / (time + duration))
        val step = (next - gain) / frames
        repeat(frames) {
            gain += step
            repeat(channels) {
                val sample = (input.short * gain).roundToInt().coerceIn(-32768, 32767)
                output.putShort(sample.toShort())
            }
        }
        gain = next
    }

    private companion object {
        const val ATTACK_SECONDS = 0.05f
        const val RELEASE_SECONDS = 0.8f
    }
}

private const val MAX_LINKED_GAIN = 3.9810717f // +12 dB
private const val SILENCE_POWER = 0.00004
private const val RECOVERY_POWER_RATIO = 10.0 // 10 dB

// Streaming K-weighted energy for Android PCM channel order. Only retain
// filter state and 100 ms energy buckets, never delay or resize a buffer.
internal class LoudnessMeter(rate: Int, private val channels: Int) {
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
    private val history = DoubleArray(30)
    private val hasCenter = channels in 5..8
    private var centerSum = 0.0
    private val centerHistory = DoubleArray(4)
    private var centerCursor = 0
    private val bucketFrames = (rate / 10).coerceAtLeast(1)
    private var frames = 0
    private var sum = 0.0
    private var cursor = 0
    private var filled = 0
    var level = 1f
        private set

    fun measure(input: ByteBuffer, count: Int): Int {
        var peak = 0
        repeat(count) {
            for (channel in 0 until channels) {
                val sample = input.short.toInt()
                peak = maxOf(peak, abs(sample))
                if (weights[channel] == 0.0) continue
                val y = highPass.filter(channel, shelf.filter(channel, sample / 32768.0))
                sum += weights[channel] * y * y
                if (hasCenter && channel == 2) centerSum += y * y
            }
            if (++frames == bucketFrames) update()
        }
        return peak
    }

    private fun update() {
        history[cursor] = sum / frames
        centerHistory[centerCursor] = centerSum / frames
        centerCursor = (centerCursor + 1) % centerHistory.size
        centerSum = 0.0
        cursor = (cursor + 1) % history.size
        filled = minOf(history.size, filled + 1)
        frames = 0
        sum = 0.0
        val window = centerHistory.size
        if (filled < window) return
        var momentary = 0.0
        var shortTerm = history.sum() / filled
        var sustainedDrop = true
        for (i in 1..window) {
            val bucket = history[(cursor + history.size - i) % history.size]
            momentary += bucket
            if (bucket < SILENCE_POWER || bucket * RECOVERY_POWER_RATIO > shortTerm) {
                sustainedDrop = false
            }
        }
        momentary /= window
        if (momentary < SILENCE_POWER) return
        // After 400 ms of quieter active audio, retire the previous loud passage.
        // Keep the recent buckets and let processBlock ramp the gain as usual.
        if (sustainedDrop) {
            for (i in 0 until history.size - window) {
                history[(cursor + i) % history.size] = 0.0
            }
            filled = window
            shortTerm = momentary
        }
        val power = maxOf(shortTerm, momentary * 0.5)
        // -18 LUFS with the -0.691 dB K-weighting offset.
        val base = sqrt(0.01858 / power)
        if (channels <= 2) {
            level = base.coerceIn(0.25, 2.0).toFloat()
            return
        }
        // A quiet, active centre can request up to 3 dB more for the whole
        // mix. Fade out the correction for effects, silence and loud scenes.
        val center = centerHistory.average()
        val presence = ((center / momentary - 0.05) / 0.15).coerceIn(0.0, 1.0)
        val headroom = (0.01858 / momentary - 1.0).coerceIn(0.0, 1.0)
        val deficit = (1.0 - center / 0.00929).coerceIn(0.0, 1.0)
        val correction = 1.0 + 0.4125 * presence * headroom * deficit
        level = (base * correction).coerceAtLeast(0.25).toFloat()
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
