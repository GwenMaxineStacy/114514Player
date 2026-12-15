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
    repeat(600) { block ->
        val out = stereo.process(input)
        check(out.contentEquals(trimmed.process(input)))
        for (i in out.indices step 2) check(abs(out[i] + out[i + 1]) <= 1)
        if (block >= 500) {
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
    repeat(900) {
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
    check(limited.peak() in 31999..32001 && limited[3] < 0 && limited[4] > 0)
    val silence = IntArray(input.size)
    repeat(400) { check(boosted.process(silence).peak() == 0) }
    println("channels=$channels silence 4s peak=0")
}

private fun checkTransitions(channels: Int) {
    val processor = processor(channels)
    fun slice(amplitude: Int): List<Int> {
        val input = tone(IntArray(channels) { amplitude })
        val peaks = List(600) { processor.process(input).peak() }
        val checkpoints = listOf(9, 39, 99, 299).map { peaks[it] }
        println("channels=$channels slice=$amplitude first=${peaks.first()} max=${peaks.max()} " +
            "last=${peaks.last()} peaks at 100/400/1000/3000ms=$checkpoints")
        check(peaks.max() <= 32001 && peaks.min() > 0)
        return peaks
    }
    val reference = slice(2400).last()
    val loud = slice(30000)
    check(loud.last() < loud.first())
    val recovery = slice(2400)
    check(recovery[99] >= reference * 0.5) { "1s peak=${recovery[99]} reference=$reference" }
    check(recovery[299] >= reference * 0.9) { "3s peak=${recovery[299]} reference=$reference" }
    check(recovery.max() <= reference * 1.01)
    check(recovery.zipWithNext().all { (a, b) -> abs(a - b) <= reference * 0.05 })
}

private fun checkBriefDip() {
    val processor = processor(2)
    val loud = tone(intArrayOf(30000, 30000))
    val quiet = tone(intArrayOf(2400, 2400))
    repeat(400) { processor.process(loud) }
    val dip = List(30) { processor.process(quiet).peak() }
    val resumed = processor.process(loud).peak()
    println("300ms dip peaks=${dip.min()}..${dip.max()} resumed=$resumed")
    check(dip.max() <= 601 && resumed <= 7501)
    val silence = IntArray(loud.size)
    repeat(100) { check(processor.process(silence).peak() == 0) }
    val afterSilence = processor.process(loud).peak()
    println("1s silence resumed=$afterSilence")
    check(afterSilence <= 7501)
    // Start the next quiet passage halfway through a meter bucket.
    repeat(33) { processor.process(loud) }
    val recovery = List(100) { processor.process(quiet).peak() }
    println("unaligned transition 300ms=${recovery[29]} 1s=${recovery.last()}")
    check(recovery[29] <= 601 && recovery.last() >= 2100)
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
    checkBriefDip()
    for (channels in listOf(2, 6, 8)) checkTransitions(channels)
}
