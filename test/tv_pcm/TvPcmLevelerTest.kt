package com.example.piliplus

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.AudioProcessor.StreamMetadata
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.roundToInt
import kotlin.math.sin

private const val RATE = 48000

private fun processor(channels: Int, trim: Int = 0): TvPcmLeveler {
    val leveler = TvPcmLeveler()
    leveler.settings = TvPcmLeveler.Settings(true, 1f, trim)
    val format = AudioFormat(RATE, channels, C.ENCODING_PCM_16BIT)
    check(leveler.configure(format) == format)
    leveler.flush(StreamMetadata.DEFAULT)
    return leveler
}

private fun TvPcmLeveler.process(samples: IntArray): IntArray {
    val buffer = ByteBuffer.allocateDirect(samples.size * 2).order(ByteOrder.nativeOrder())
    for (sample in samples) buffer.putShort(sample.toShort())
    buffer.flip()
    queueInput(buffer)
    val result = output
    check(!buffer.hasRemaining() && result.remaining() == samples.size * 2)
    return IntArray(samples.size) { result.short.toInt() }
}

private fun tone(amplitudes: IntArray) = IntArray(480 * amplitudes.size) { i ->
    val frame = i / amplitudes.size
    (amplitudes[i % amplitudes.size] * sin(2 * PI * frame / 48)).roundToInt()
}

private fun IntArray.peak() = maxOf { abs(it) }

private fun checkStereo(export: File?) {
    val stereo = processor(2)
    val trimmed = processor(2, 15)
    val input = tone(intArrayOf(7000, -7000))
    var energy = 0.0
    val second = ByteBuffer.allocate(RATE * 4).order(ByteOrder.LITTLE_ENDIAN)
    repeat(1300) { block ->
        val out = stereo.process(input)
        check(out.contentEquals(trimmed.process(input)))
        for (i in out.indices step 2) check(abs(out[i] + out[i + 1]) <= 1)
        if (block >= 1200) {
            for (sample in out) second.putShort(sample.toShort())
            energy += out.sumOf { (it / 32768.0) * (it / 32768.0) }
        }
    }
    // At 1 kHz the K-weighting gain approximately cancels the loudness offset.
    val estimate = 10 * log10(energy / RATE)
    println("1kHz stereo final second estimated LUFS=$estimate opposite phase, trim 0/+15 identical")
    check(abs(estimate + 18) < 0.2)
    export?.writeBytes(second.array())
}

private fun checkLinked(channels: Int) {
    val amplitudes = intArrayOf(800, -400, 600, -200, 400, -600, 200, -800).copyOf(channels)
    val input = tone(amplitudes)
    val normal = processor(channels)
    val boosted = processor(channels, 15)
    var base = 0
    var peak = 0
    repeat(1200) {
        base = normal.process(input).peak()
        val out = boosted.process(input)
        peak = out.peak()
        for (frame in out.indices step channels) {
            for (channel in amplitudes.indices) {
                // Compare the actual quantized PCM samples, including near zero crossings.
                val expected = if (input[frame] == 0) 0.0 else
                    out[frame] * input[frame + channel].toDouble() / input[frame]
                check(abs(out[frame + channel] - expected) <= 1.01)
            }
        }
    }
    val db = 20 * log10(peak.toDouble() / base)
    println("channels=$channels linked ratio error <=1.01 LSB, peaks=$base/$peak trim dB=$db")
    check(abs(db - 15) < 0.1)
    val impulse = IntArray(input.size)
    impulse[3] = -32768
    impulse[4] = 32767
    val limited = boosted.process(impulse)
    println("channels=$channels LFE=${limited[3]} positive=${limited[4]} peak=${limited.peak()}")
    check(limited.peak() in 32766..32767 && limited[3] < 0 && limited[4] > 0)
    val silence = IntArray(input.size)
    repeat(400) { check(boosted.process(silence).peak() == 0) }
    println("channels=$channels silence 4s peak=0")
}

private fun checkLockedGain(channels: Int) {
    val processor = processor(channels)
    val music = tone(IntArray(channels) { 1800 })
    repeat(1200) { processor.process(music) }
    val reference = processor.process(music)
    val pulse = music.copyOf()
    pulse[12 * channels] = 32767
    val limited = processor.process(pulse)
    for (i in limited.indices) {
        if (i / channels != 12) check(limited[i] == reference[i])
    }
    val loud = tone(IntArray(channels) { 5400 })
    repeat(600) {
        check(abs(processor.process(loud).peak() - 3 * reference.peak()) <= 2)
    }
    check(processor.process(music).contentEquals(reference))
    processor.flush(StreamMetadata.DEFAULT)
    check(processor.process(music).contentEquals(reference))
    println("channels=$channels isolated peak, 3x dynamics and seek OK")
}

private fun checkMetadata() {
    val processor = processor(8)
    processor.settings = TvPcmLeveler.Settings(true, 0.125f, 15, 2f)
    val input = tone(IntArray(8) { 10000 })
    val expected = (10000 * 0.125 * 5.623413 * 2).roundToInt()
    repeat(1200) { check(processor.process(input).peak() == expected) }
    processor.settings = TvPcmLeveler.Settings(true, 0f, 15, 2f)
    check(processor.process(input).peak() == 0)
    processor.settings = TvPcmLeveler.Settings(false, 1f)
    check(processor.process(input).contentEquals(input))
    println("metadata, master volume before trim, mute and bypass OK")
}

fun main(args: Array<String>) {
    for (encoding in listOf(C.ENCODING_AC3, C.ENCODING_E_AC3, C.ENCODING_E_AC3_JOC)) {
        val leveler = TvPcmLeveler()
        check(leveler.configure(AudioFormat(RATE, 6, encoding)) == AudioFormat.NOT_SET)
        check(!leveler.isActive)
        println("encoded format=$encoding active=${leveler.isActive}")
    }
    checkStereo(args.singleOrNull()?.let { File(it) })
    checkLinked(6)
    checkLinked(8)
    checkMetadata()
    for (channels in listOf(2, 6, 8)) checkLockedGain(channels)
}
