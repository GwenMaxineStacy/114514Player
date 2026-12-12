package com.example.piliplus

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sqrt

@UnstableApi
internal class TvPcmLeveler : BaseAudioProcessor() {
    data class Settings(val leveling: Boolean, val boost: Float)

    @Volatile
    var settings = Settings(false, 1f)
    private var applied = settings
    private var gain = 1f

    override fun onConfigure(input: AudioFormat): AudioFormat {
        return if (input.encoding == C.ENCODING_PCM_16BIT &&
            input.sampleRate > 0 && input.channelCount > 0
        ) input else AudioFormat.NOT_SET
    }

    override fun onFlush() {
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
        var energy = 0L
        var peak = 0
        repeat(samples) {
            val sample = input.short.toInt()
            peak = maxOf(peak, abs(sample))
            energy += sample * sample
        }
        input.position(start)

        val rms = sqrt(energy.toDouble() / samples).toFloat()
        val level = if (applied.leveling && rms >= NOISE_FLOOR) {
            minOf(MAX_GAIN, TARGET_RMS / rms, TARGET_PEAK / peak)
        } else {
            1f
        }
        val target = level * applied.boost
        val time = if (target < gain) ATTACK_SECONDS else RELEASE_SECONDS
        val duration = frames.toFloat() / inputAudioFormat.sampleRate
        val ceiling = Short.MAX_VALUE.toFloat() / peak.coerceAtLeast(1)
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
        const val TARGET_RMS = 0.12f * 32768
        const val TARGET_PEAK = 0.75f * 32768
        const val MAX_GAIN = 4f
        const val NOISE_FLOOR = 0.003f * 32768
        const val ATTACK_SECONDS = 0.05f
        const val RELEASE_SECONDS = 0.6f
    }
}
