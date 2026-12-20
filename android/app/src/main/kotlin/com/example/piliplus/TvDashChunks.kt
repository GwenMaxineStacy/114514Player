package com.example.piliplus

import android.net.Uri
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import java.io.EOFException
import java.io.IOException
import java.io.InterruptedIOException
import java.net.URI
import java.util.ArrayDeque
import java.util.Locale
import java.util.concurrent.CancellationException
import java.util.concurrent.ExecutionException
import java.util.concurrent.Future
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.SynchronousQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

// Match VideoUtils.tvDashBackups without rebuilding signed URLs.
private val peerPath = Regex("""https?://[\d.]+(:\d+)?/v\d/resource.*""")
internal fun dashDirectHost(url: String): String? {
    val uri = runCatching { URI(url) }.getOrNull() ?: return null
    val host = uri.host?.lowercase() ?: return null
    if (uri.scheme?.lowercase() !in listOf("http", "https")) return null
    if (host == "proxy-tf-all-ws.bilivideo.com" || host.contains(".mcdn.") ||
        host.endsWith(".szbdyd.com") || uri.query?.split('&')?.contains("os=mcdn") == true ||
        peerPath.matches(url)
    ) return null
    return host
}

internal fun Map<String, List<String>>.validateDashIdentity(total: Long?, expected: Long?, tag: String?) {
    val encoding = header("Content-Encoding")
    val actualTag = header("ETag")
    if (total == null || (expected != null && expected != total) ||
        (tag != null && actualTag != null && tag != actualTag) ||
        (encoding != null && !encoding.equals("identity", true))
    ) throw IOException("Inconsistent DASH resource")
}

@UnstableApi
internal class TvDashChunks(
    private val factory: TvDashDataSource.Factory,
    private val nodes: List<Uri>,
    private val request: DataSpec,
    private val listeners: List<TransferListener>,
) {
    companion object {
        private const val MIN_BLOCK = 64 * 1024
        // No backlog across seeks. A socket that ignores interruption occupies one of
        // these slots until its own timeout. Saturation falls back to the caller thread.
        private val workers = ThreadPoolExecutor(
            0, 6, 10, TimeUnit.SECONDS, SynchronousQueue(),
            { task -> Thread(task, "TvDashRange").apply { isDaemon = true } },
        )

        fun supports(spec: DataSpec) = spec.httpMethod == DataSpec.HTTP_METHOD_GET &&
            spec.httpBody == null && !spec.isFlagSet(DataSpec.FLAG_ALLOW_GZIP) &&
            (spec.length < 0 || spec.length >= 2 * MIN_BLOCK) &&
            spec.httpRequestHeaders.keys.none { it.equals("Range", true) }
    }

    private data class Block(
        val data: ByteArray, val size: Int, val total: Long, val uri: Uri,
        val headers: Map<String, List<String>>,
    )
    private data class Pending(
        val node: Uri,
        val position: Long,
        val size: Long,
        val result: Future<Block>,
    )

    // About half a second at the representation bitrate. One reusable array per node.
    private val blockSize = when {
        factory.bandwidth <= 0 -> 128 * 1024
        else -> (factory.bandwidth / 16).coerceIn(MIN_BLOCK.toLong(), 256L * 1024).toInt()
    }.let { if (request.length < 0) it else minOf(it.toLong(), request.length / 2).toInt() }
    private val pending = ArrayDeque<Pending>()
    private var next = 0L
    private var limit = if (request.length < 0) Long.MAX_VALUE - request.position else request.length
    private var block: Block? = null
    private var consumed = 0
    private var sampleStart = System.nanoTime()
    private var sampleBytes = 0L
    private var reported = false
    private var headRetries = 0
    @Volatile private var cancelled = false
    var stalled: Uri? = null
        private set
    var total: Long? = null
        private set
    var uri: Uri? = null
        private set
    var headers = emptyMap<String, List<String>>()
        private set
    val tag get() = headers.header("ETag")

    fun open(): Long {
        headRetries = 0
        for (node in nodes) schedule(node, null)
        val first = awaitHead()
        if (request.length > first.total - request.position) throw EOFException("DASH range exceeds file")
        total = first.total
        limit = minOf(limit, first.total - request.position)
        synchronized(this) {
            checkActive()
            while ((pending.size - 1) * blockSize >= limit) {
                pending.removeLast().result.cancel(true)
            }
        }
        headers = first.headers
        uri = first.uri
        block = first
        return limit
    }

    private fun checkActive() {
        if (cancelled || Thread.currentThread().isInterrupted) throw InterruptedIOException()
    }

    @Synchronized
    private fun schedule(node: Uri, reuse: ByteArray?) {
        checkActive()
        if (next >= limit) return
        val size = minOf(blockSize.toLong(), limit - next)
        val spec = request.subrange(next, size).withUri(node)
        try {
            pending.addLast(
                Pending(
                    node = node,
                    position = next,
                    size = size,
                    result = workers.submit<Block> { fetch(spec, reuse) },
                ),
            )
        } catch (e: RejectedExecutionException) {
            throw IOException(e)
        }
        next += size
    }

    private fun fetch(spec: DataSpec, reuse: ByteArray?): Block {
        checkActive()
        val source = factory.upstream.createDataSource()
        try {
            listeners.forEach(source::addTransferListener)
            val opened = source.open(spec)
            checkActive()
            val response = source.responseHeaders
            val range = response.dashRange(spec.position) ?: throw IOException("Missing DASH Content-Range")
            val resourceSize = range.total ?: throw IOException("Unknown DASH resource size")
            response.validateDashIdentity(resourceSize, null, null)
            val size = minOf(spec.length, resourceSize - spec.position)
            if (range.last - spec.position + 1 != size ||
                (opened >= 0 && opened != size && opened != spec.length) ||
                response.header("Content-Length")?.let { it.toLongOrNull() != size } == true
            ) throw IOException("Unexpected DASH block size")
            val bytes = reuse ?: ByteArray(blockSize)
            var offset = 0
            while (offset < size) {
                checkActive()
                val count = source.read(bytes, offset, size.toInt() - offset)
                if (count <= 0) throw EOFException("Incomplete DASH block")
                offset += count
            }
            return Block(bytes, offset, resourceSize, source.uri ?: spec.uri, response)
        } finally {
            source.close()
        }
    }

    private fun awaitHead(): Block {
        val head = synchronized(this) {
            checkActive()
            pending.first
        }
        val timeout = (factory.bufferedMs() / 3).coerceIn(1500L, 5000L)
        val ready = try {
            head.result.get(timeout, TimeUnit.MILLISECONDS)
        } catch (e: TimeoutException) {
            if (retryHead(head)) return awaitHead()
            stalled = head.node
            throw IOException(e)
        } catch (e: ExecutionException) {
            throw IOException(e.cause)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            throw InterruptedIOException()
        } catch (_: CancellationException) {
            throw InterruptedIOException()
        }
        checkActive()
        ready.headers.validateDashIdentity(ready.total, total, tag)
        headRetries = 0
        return ready
    }

    /** Retry a stuck first range on another direct node while preserving order. */
    private fun retryHead(head: Pending): Boolean {
        if (headRetries >= 1) return false
        val alternate = synchronized(this) {
            pending.asSequence()
                .drop(1)
                .map { it.node }
                .firstOrNull { it != head.node }
                ?: nodes.firstOrNull { it != head.node }
        } ?: return false
        synchronized(this) {
            if (pending.firstOrNull() !== head) return false
            pending.removeFirst()
            head.result.cancel(true)
            val spec = request.subrange(head.position, head.size).withUri(alternate)
            val replacement = try {
                workers.submit<Block> { fetch(spec, null) }
            } catch (_: RejectedExecutionException) {
                pending.addFirst(head)
                return false
            }
            pending.addFirst(Pending(alternate, head.position, head.size, replacement))
            headRetries++
            factory.onStats("DASH 并行 · 队首重试 ${head.node} → ${alternate}")
            return true
        }
    }

    @Synchronized
    private fun report(size: Int) {
        checkActive()
        sampleBytes += size
        val now = System.nanoTime()
        val elapsed = now - sampleStart
        if (!reported || elapsed >= 500_000_000L) {
            val rate = sampleBytes * 1000.0 / elapsed.coerceAtLeast(1L)
            factory.onStats(String.format(Locale.US, "%d · %.1f MB/s", pending.size, rate))
            reported = true
            if (elapsed >= 500_000_000L) {
                sampleBytes = 0
                sampleStart = now
            }
        }
    }

    fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        checkActive()
        var current = checkNotNull(block)
        if (consumed == current.size) {
            val finished = synchronized(this) { pending.removeFirst() }
            schedule(finished.node, current.data)
            current = awaitHead()
            block = current
            consumed = 0
        }
        if (consumed == 0) report(current.size)
        val count = minOf(length, current.size - consumed)
        current.data.copyInto(buffer, offset, consumed, consumed + count)
        consumed += count
        return count
    }

    @Synchronized
    fun close() {
        if (cancelled) return
        cancelled = true
        for (item in pending) item.result.cancel(true)
        if (reported) factory.onStats("0 · 0.0 MB/s")
    }
}
