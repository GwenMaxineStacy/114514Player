package com.example.piliplus

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import java.io.EOFException
import java.io.IOException
import java.io.InterruptedIOException

private val contentRange = Regex("""bytes\s+(\d+)-(\d+)/(\d+|\*)""", RegexOption.IGNORE_CASE)

internal fun Map<String, List<String>>.header(name: String) =
    entries.firstOrNull { it.key.equals(name, ignoreCase = true) }?.value?.firstOrNull()?.trim()

internal data class DashRange(val last: Long, val total: Long?)

internal fun Map<String, List<String>>.dashRange(position: Long): DashRange? {
    val header = header("Content-Range") ?: return null
    // Media3 also accepts a 416 at the exact end of the file (bytes */size).
    if (header.startsWith("bytes */", ignoreCase = true)) return null
    val range = contentRange.matchEntire(header) ?: throw IOException("Invalid DASH Content-Range")
    val (start, end, size) = range.destructured
    if (start.toLongOrNull() != position) throw IOException("Unexpected DASH range start")
    val last = end.toLongOrNull() ?: throw IOException("Invalid DASH range end")
    val total = if (size == "*") null else size.toLongOrNull()
        ?: throw IOException("Invalid DASH resource size")
    if (last < position || (total != null && last >= total)) {
        throw IOException("Invalid DASH range bounds")
    }
    return DashRange(last, total)
}

@UnstableApi
internal class TvDashDataSource private constructor(
    private val upstream: DataSource,
    private val mirrors: List<Uri>,
    private val factory: Factory,
) : DataSource by upstream {
    // One cursor per representation for the whole session, including seeks and renderer restarts.
    class Factory(
        val upstream: DataSource.Factory,
        primary: String,
        backups: List<String>,
        private val parallel: Boolean = false,
        val bandwidth: Long = 0,
        val bufferedMs: () -> Long = { 0L },
        val nanoTime: () -> Long = System::nanoTime,
        val onStats: (String) -> Unit = {},
        val onDelivery: (List<Long>) -> Unit = {},
    ) : DataSource.Factory {
        private val urls = if (parallel) (listOf(primary) + backups).distinct()
            else listOf(primary) + backups.take(3)
        private val hosts = if (parallel) urls.associateWith(::dashDirectHost) else emptyMap()
        private val ordered = if (parallel) urls.sortedBy { hosts[it] == null } else urls
        private val mirrors = ordered.map(Uri::parse)
        private val directCount = ordered.takeWhile { hosts[it] != null }.size

        fun nodes(): List<Uri> {
            val start = current
            return (start until directCount).distinctBy { hosts[ordered[it]] }.map { mirrors[it] }
        }

        fun resumeOrder(stalled: Uri): Iterator<Int> {
            // A temporary stall must not permanently discard a viable direct mirror.
            val start = current
            val direct = (start until directCount).sortedBy { mirrors[it] == stalled }
            return (direct + (maxOf(start, directCount)..mirrors.lastIndex)).iterator()
        }

        @Volatile var current = 0
            private set

        @Synchronized
        fun advance(failed: Int): Boolean {
            if (failed == mirrors.lastIndex) return false
            if (failed == current) current++
            return true
        }

        override fun createDataSource(): DataSource =
            TvDashDataSource(upstream.createDataSource(), mirrors, this)
    }

    private lateinit var request: DataSpec
    private var index = 0
    private var delivered = 0L
    private var length = C.LENGTH_UNSET.toLong()
    private val listeners = mutableListOf<TransferListener>()
    @Volatile private var chunks: TvDashChunks? = null
    @Volatile private var closed = false
    private var expectedTotal: Long? = null
    private var expectedTag: String? = null
    private var resume: Iterator<Int>? = null
    private var readNanos = 0L
    private var sampleBytes = 0L
    private var sampleStartBufferMs = 0L
    private var slowBufferMs = 0L
    private var slowMirror: Int? = null
    private var fallbackIndex: Int? = null
    private var retryWindowNanos = 12_000_000_000L
    private var fullResponseIndex: Int? = null
    private var probeAt = Long.MAX_VALUE
    private var probeDelaySeconds = 8L

    override fun addTransferListener(transferListener: TransferListener) {
        upstream.addTransferListener(transferListener)
        if (transferListener !in listeners) listeners.add(transferListener)
    }

    override fun getUri(): Uri? = chunks?.uri ?: upstream.uri
    override fun getResponseHeaders() = chunks?.headers ?: upstream.responseHeaders

    override fun open(dataSpec: DataSpec): Long {
        closed = false
        request = dataSpec
        delivered = 0
        length = dataSpec.length
        expectedTotal = null
        expectedTag = null
        resume = null
        slowMirror = null
        fallbackIndex = null
        retryWindowNanos = 12_000_000_000L
        fullResponseIndex = null
        probeAt = Long.MAX_VALUE
        probeDelaySeconds = 8L
        val nodes = factory.nodes()
        if (nodes.isNotEmpty() && TvDashChunks.supports(dataSpec)) {
            val session = TvDashChunks(factory, nodes, dataSpec, listeners.toList())
            chunks = session
            try {
                checkActive()
                length = session.open()
                expectedTotal = session.total
                expectedTag = session.tag
                return length
            } catch (_: IOException) {
                stopChunks(session)
            }
        }
        return openRemaining()
    }

    private fun checkActive() {
        if (closed || Thread.currentThread().isInterrupted) throw InterruptedIOException()
    }

    private fun stopChunks(session: TvDashChunks) {
        session.close()
        chunks = null
        checkActive()
        resume = session.stalled?.let(factory::resumeOrder)
        if (session.stalled != null && factory.bandwidth > 0) scheduleProbe()
    }

    private fun scheduleProbe() {
        // Require useful single-stream progress before spending bandwidth
        // on another parallel window. Back off on repeated stalls.
        probeAt = delivered + factory.bandwidth * probeDelaySeconds / 8
        probeDelaySeconds = minOf(60L, probeDelaySeconds * 2)
    }

    private fun probeParallel() {
        if (factory.bufferedMs() < 15_000L) return
        probeAt = Long.MAX_VALUE
        val expected = expectedTotal ?: return
        val remaining = length - delivered
        if (remaining <= 0) return
        val spec = request.subrange(delivered, remaining)
        if (!TvDashChunks.supports(spec)) return
        val nodes = factory.nodes().sortedBy { it != mirrors[index] }
        if (nodes.size < 2) return

        // Keep the healthy socket at the current byte until a matching
        // range arrives. Failed probes resume it without a new HTTP request.
        val candidate = TvDashChunks(factory, nodes, spec, listeners.toList())
        chunks = candidate
        try {
            checkActive()
            candidate.open(probe = true)
            checkActive()
            if (candidate.total != expected || (expectedTag != null && candidate.tag != expectedTag)) {
                throw IOException("DASH probe identity changed")
            }
        } catch (_: IOException) {
            candidate.close()
            chunks = null
            checkActive()
            if (candidate.stalled != null) scheduleProbe()
            factory.onStats("DASH 单线 · ${index + 1}/${mirrors.size}")
            return
        }
        try {
            upstream.close()
        } catch (_: IOException) {
            // The verified parallel window owns subsequent reads.
        }
        expectedTag = candidate.tag
        fallbackIndex = null
        resume = null
        factory.onStats("DASH 恢复并行 · ${nodes.size} 个候选节点")
    }

    private fun openRemaining(): Long {
        while (true) {
            checkActive()
            index = resume?.next() ?: factory.current
            try {
                val bytesLeft = if (length < 0) length else length - delivered
                val remaining = request.subrange(delivered, bytesLeft).withUri(mirrors[index])
                val size = upstream.open(remaining)
                val headers = upstream.responseHeaders
                val total = headers.dashRange(remaining.position)?.total
                val initialSize = total ?: if (remaining.position == 0L &&
                    headers.header("Content-Range") == null && remaining.length < 0
                ) headers.header("Content-Length")?.toLongOrNull()?.takeIf { it > 0 } else null
                readNanos = 0
                sampleBytes = 0
                if (expectedTotal != null) {
                    // DefaultHttpDataSource skips to the requested position on HTTP 200.
                    // A different mirror must prove identity with a strong ETag.
                    // Allow the original full-response URL to resume without one.
                    val tag = expectedTag
                    val sameSource = index == fullResponseIndex && index == fallbackIndex &&
                        tag == headers.header("ETag") && size == bytesLeft
                    val sameStrongTag = tag != null && tag.startsWith('"') && tag.endsWith('"') &&
                        tag == headers.header("ETag")
                    val fullSize = if (headers.header("Content-Range") == null &&
                        (sameSource || sameStrongTag)
                    ) headers.header("Content-Length")?.toLongOrNull() else null
                    headers.validateDashIdentity(total ?: fullSize, expectedTotal, tag)
                } else if (factory.bandwidth > 0 && initialSize != null && delivered == 0L &&
                    (headers.header("Content-Encoding") ?: "identity").equals("identity", true)
                ) {
                    expectedTotal = initialSize
                    if (total == null) fullResponseIndex = index
                    expectedTag = headers.header("ETag")
                }
                if (length == C.LENGTH_UNSET.toLong()) {
                    // An open-ended request may receive only a prefix of the remaining file.
                    length = when {
                        total != null -> total - request.position
                        size >= 0 -> delivered + size
                        else -> return size
                    }
                }
                if (factory.bandwidth > 0 && fallbackIndex == null) {
                    factory.onStats("DASH 单线 · ${index + 1}/${mirrors.size}")
                }
                return length - delivered
            } catch (error: IOException) {
                switchMirror(error)
            }
        }
    }

    private fun switchMirror(error: IOException) {
        if (closed || Thread.currentThread().isInterrupted) throw error
        if (!(resume?.hasNext() ?: factory.advance(index))) throw error
        try {
            upstream.close()
        } catch (_: IOException) {
            // A disconnected socket can also fail during close.
        }
    }

    // Measure only blocking reads. Time spent paused or waiting for the player
    // to consume its buffer must never make a healthy connection look slow.
    private fun recordRead(count: Int, elapsed: Long) {
        val buffered = factory.bufferedMs()
        if (buffered >= 15_000) {
            retryWindowNanos = 12_000_000_000L
            readNanos = 0
            sampleBytes = 0
            return
        }
        readNanos += elapsed
        sampleBytes += count
        if (readNanos < 4_000_000_000L) return
        // After a full circuit, require sustained slow reads before another
        // attempt. Pauses and time waiting for playback do not count.
        if (index == fallbackIndex && readNanos < retryWindowNanos) return
        val bitsPerSecond = sampleBytes * 8e9 / readNanos
        // Leave enough reserve to reconnect when a slow link drains the queue.
        val draining = sampleStartBufferMs - buffered >= 2000
        if ((buffered < 2500 || draining) && bitsPerSecond < factory.bandwidth * 0.9) {
            if (bitsPerSecond >= factory.bandwidth * 0.5 && readNanos < 8_000_000_000L) return
            slowMirror = index
            slowBufferMs = buffered
        }
        readNanos = 0
        sampleBytes = 0
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (delivered == this.length) return C.RESULT_END_OF_INPUT
        // Return the last successful bytes first. A failed reopen must not
        // make the caller lose those bytes or read them twice.
        slowMirror?.let { slow ->
            slowMirror = null
            val buffered = factory.bufferedMs()
            if (buffered < 2500 || buffered <= slowBufferMs) {
                checkActive()
                if (slow == fallbackIndex) {
                    retryWindowNanos = minOf(48_000_000_000L, retryWindowNanos * 2)
                    val candidates = factory.resumeOrder(mirrors[slow]).asSequence()
                        .filter { it != slow }.toList()
                    if (candidates.isNotEmpty()) resume = (candidates + slow).iterator()
                }
                val remaining = resume ?: (slow + 1..mirrors.lastIndex).iterator()
                if (remaining.hasNext()) {
                    if (fallbackIndex == null) {
                        fallbackIndex = slow
                        resume = (remaining.asSequence() + slow).iterator()
                    }
                    switchMirror(IOException("DASH throughput below playback rate"))
                    openRemaining()
                    if (index == slow) {
                        factory.onStats("DASH 单线 · 原线路重连 ${index + 1}/${mirrors.size}")
                    } else {
                        factory.onStats("DASH 单线 · 低速切换 ${slow + 1} → ${index + 1}")
                    }
                }
            }
        }
        if (delivered >= probeAt) probeParallel()
        chunks?.let { session ->
            try {
                val count = session.read(buffer, offset, length)
                delivered += count
                return count
            } catch (_: IOException) {
                stopChunks(session)
                openRemaining()
            }
        }
        while (true) {
            checkActive()
            try {
                val monitor = mirrors.size > 1 && factory.bandwidth > 0 &&
                    expectedTotal != null
                if (monitor && readNanos == 0L) sampleStartBufferMs = factory.bufferedMs()
                val start = if (monitor) factory.nanoTime() else 0L
                val count = upstream.read(buffer, offset, length)
                if (count == C.RESULT_END_OF_INPUT && delivered < this.length) {
                    throw EOFException("Incomplete DASH response")
                }
                if (count > 0) {
                    delivered += count
                    if (monitor) recordRead(count, factory.nanoTime() - start)
                }
                return count
            } catch (error: IOException) {
                switchMirror(error)
                openRemaining()
            }
        }
    }

    override fun close() {
        closed = true
        chunks?.close()
        chunks = null
        upstream.close()
    }
}
