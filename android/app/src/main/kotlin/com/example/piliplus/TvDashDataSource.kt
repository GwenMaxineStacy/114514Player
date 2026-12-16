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
        val onStats: (String) -> Unit = {},
    ) : DataSource.Factory {
        private val urls = if (parallel) (listOf(primary) + backups).distinct()
            else listOf(primary) + backups.take(3)
        private val hosts = if (parallel) urls.associateWith(::dashDirectHost) else emptyMap()
        private val ordered = if (parallel) urls.sortedBy { hosts[it] == null } else urls
        private val mirrors = ordered.map(Uri::parse)
        private val directCount = ordered.takeWhile { hosts[it] != null }.size

        fun nodes(): List<Uri> {
            val start = current
            if (directCount - start < 2) return emptyList()
            return (start until directCount).distinctBy { hosts[ordered[it]] }.take(3).map { mirrors[it] }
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
        val nodes = factory.nodes()
        if (nodes.size >= 2 && TvDashChunks.supports(dataSpec)) {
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
                if (expectedTotal != null) {
                    // DefaultHttpDataSource skips to the requested position on HTTP 200.
                    // Accept a full response only with the original strong ETag and size.
                    val tag = expectedTag
                    val fullSize = if (headers.header("Content-Range") == null &&
                        tag != null && tag.startsWith('"') && tag.endsWith('"') &&
                        tag == headers.header("ETag")
                    ) headers.header("Content-Length")?.toLongOrNull() else null
                    headers.validateDashIdentity(total ?: fullSize, expectedTotal, tag)
                }
                if (length == C.LENGTH_UNSET.toLong()) {
                    // An open-ended request may receive only a prefix of the remaining file.
                    length = when {
                        total != null -> total - request.position
                        size >= 0 -> delivered + size
                        else -> return size
                    }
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

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (delivered == this.length) return C.RESULT_END_OF_INPUT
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
                val count = upstream.read(buffer, offset, length)
                if (count == C.RESULT_END_OF_INPUT && delivered < this.length) {
                    throw EOFException("Incomplete DASH response")
                }
                if (count > 0) delivered += count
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
