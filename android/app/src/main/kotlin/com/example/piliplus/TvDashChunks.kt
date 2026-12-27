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
import java.net.SocketException
import java.net.SocketTimeoutException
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
        // Each range can hold 1 MiB. Keep a second window for seeks and
        // stalled sockets, leaving most of the heap for decoding and UI.
        internal val capacity = Runtime.getRuntime().let {
            minOf(it.maxMemory() / (16L * 1024 * 1024), it.availableProcessors() * 4L)
                .coerceAtLeast(2L).toInt()
        }
        // No backlog across seeks. A socket that ignores interruption occupies one of
        // these slots until its own timeout. Saturation falls back to the caller thread.
        private val workers = ThreadPoolExecutor(
            0, capacity * 2, 10, TimeUnit.SECONDS, SynchronousQueue(),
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
        val elapsedNanos: Long,
    )
    private class OpenFailure(cause: IOException) : IOException(cause)
    private class Progress {
        @Volatile var bytes = 0
    }
    private data class Pending(
        val node: Uri,
        val position: Long,
        val size: Long,
        val result: Future<Block>,
        val progress: Progress,
    )

    // Keep the initial window close to one second of video, even if all
    // hosts share a single bottleneck. Keep two ranges on a single host.
    private val width = nodes.size.coerceIn(2, capacity)
    private var cursor = 0
    private val rates = mutableMapOf<Uri, Double>()
    private val delivered = LongArray(nodes.size)
    private val cooldownUntil = mutableMapOf<Uri, Long>()
    private val cooldownWindows = mutableMapOf<Uri, Int>()
    private val blockSize = when {
        factory.bandwidth <= 0 -> maxOf(MIN_BLOCK, 256 * 1024 / width)
        else -> (factory.bandwidth / 8 / width).coerceIn(MIN_BLOCK.toLong(), 256L * 1024).toInt()
    }.let {
        if (request.length < 0) it else (request.length / width).coerceIn(MIN_BLOCK.toLong(), it.toLong()).toInt()
    }
    // Keep the first window small for startup and seeks. At high bitrates,
    // amortize HTTP round trips over up to 1 MiB per subsequent range.
    private val steadySize = maxOf(factory.bandwidth / 48, minOf(factory.bandwidth / 16, 256L * 1024))
        .coerceIn(blockSize.toLong(), 1024L * 1024)
    private val pending = ArrayDeque<Pending>()
    private var next = 0L
    private var limit = if (request.length < 0) Long.MAX_VALUE - request.position else request.length
    private var block: Block? = null
    private var consumed = 0
    private var sampleStart = System.nanoTime()
    private var sampleBytes = 0L
    private var reported = false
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

    fun open(probe: Boolean = false): Long {
        fillWindow(null)
        val first = awaitHead(probe)
        if (request.length > first.total - request.position) throw EOFException("DASH range exceeds file")
        total = first.total
        limit = minOf(limit, first.total - request.position)
        synchronized(this) {
            checkActive()
            while (pending.last.position >= limit) {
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

    // Rotate through extra hosts when there are more than the device can
    // service at once. A recovering host gets a new slot after its cooldown.
    @Synchronized
    private fun fillWindow(reuse: ByteArray?) {
        checkActive()
        var spare = reuse
        while (pending.size < width && next < limit) {
            val busy = pending.mapTo(mutableSetOf()) { it.node }
            val available = nodes.indices.firstNotNullOfOrNull { offset ->
                val index = (cursor + offset) % nodes.size
                val node = nodes[index]
                index.takeIf { node !in busy && next >= (cooldownUntil[node] ?: 0L) }
            }
            val node = if (available != null) {
                cursor = (available + 1) % nodes.size
                nodes[available]
            } else {
                // Keep two independent ranges when only one host is healthy.
                if (pending.size >= 2) return
                nodes.filter { next >= (cooldownUntil[it] ?: 0L) }.maxByOrNull { rates[it] ?: 0.0 }
                    ?: nodes.minBy { cooldownUntil[it] ?: 0L }
            }
            if (!schedule(node, spare)) return
            spare = null
        }
    }

    private fun rangeSize(node: Uri): Long {
        if (total == null) return blockSize.toLong()
        val rate = rates[node] ?: return blockSize.toLong()
        val fastest = rates.values.maxOrNull() ?: return blockSize.toLong()
        // Ignore small differences. Reduce the slow peer's share so parallel
        // ranges of different sizes can finish at roughly the same time.
        val share = if (rate * 2 >= fastest) steadySize else (steadySize * rate / fastest).toLong()
        // A completed range must fit inside the next read deadline even
        // when several otherwise healthy hosts share the last mile.
        val secondOfData = (rate * 1_000_000_000L).toLong()
        return minOf(share, secondOfData).coerceAtLeast(MIN_BLOCK.toLong())
    }

    private fun schedule(node: Uri, reuse: ByteArray?): Boolean {
        checkActive()
        if (next >= limit) return false
        val size = minOf(rangeSize(node), limit - next)
        val spec = request.subrange(next, size).withUri(node)
        val progress = Progress()
        try {
            pending.addLast(
                Pending(
                    node = node,
                    position = next,
                    size = size,
                    result = workers.submit<Block> { fetch(spec, reuse, progress) },
                    progress = progress,
                ),
            )
        } catch (e: RejectedExecutionException) {
            if (pending.isNotEmpty()) return false
            throw IOException(e)
        }
        next += size
        return true
    }

    private fun fetch(spec: DataSpec, reuse: ByteArray?, progress: Progress): Block {
        checkActive()
        val start = System.nanoTime()
        val source = factory.upstream.createDataSource()
        try {
            listeners.forEach(source::addTransferListener)
            val opened = try {
                source.open(spec)
            } catch (error: IOException) {
                throw OpenFailure(error)
            }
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
            val bytes = reuse?.takeIf { it.size >= size } ?: ByteArray(size.toInt())
            var offset = 0
            while (offset < size) {
                checkActive()
                val count = source.read(bytes, offset, size.toInt() - offset)
                if (count <= 0) throw EOFException("Incomplete DASH block")
                offset += count
                progress.bytes = offset
            }
            return Block(bytes, offset, resourceSize, source.uri ?: spec.uri, response, System.nanoTime() - start)
        } finally {
            source.close()
        }
    }

    // Only use a completed, valid range as evidence that a node is responsive.
    @Synchronized
    private fun readyPeer(head: Pending): Uri? {
        checkActive()
        for (item in pending) {
            if (item.node == head.node || !item.result.isDone || item.result.isCancelled) continue
            if (next < (cooldownUntil[item.node] ?: 0L)) continue
            val ready = try {
                item.result.get()
            } catch (_: ExecutionException) {
                continue
            }
            // A short final range can finish early even on a slower link.
            if (ready.size < head.size || (total != null && ready.total != total)) continue
            val otherTag = ready.headers.header("ETag")
            if (tag != null && otherTag != null && otherTag != tag) continue
            return item.node
        }
        return null
    }

    private fun waitForBlock(head: Pending, retry: Boolean): Block {
        val buffered = factory.bufferedMs()
        val timeout = (buffered / 3).coerceIn(1500L, 5000L)
        try {
            return head.result.get(300, TimeUnit.MILLISECONDS)
        } catch (_: TimeoutException) {
            val initialBytes = head.progress.bytes
            val peer = readyPeer(head)
            if (peer != null && !retry) synchronized(this) {
                if (pending.size == width) schedule(peer, null)
            }
            // Shorten the wait only when a different CDN has proven usable.
            val deadline = if (peer != null && buffered < 2500 && !retry) 750L else timeout
            try {
                return head.result.get(deadline - 300, TimeUnit.MILLISECONDS)
            } catch (error: TimeoutException) {
                // Don't discard a mostly downloaded range when all peers are slow.
                val received = head.progress.bytes
                if (peer != null || received <= initialBytes || received * 2 < head.size) throw error
                return head.result.get(1500, TimeUnit.MILLISECONDS)
            }
        }
    }

    private fun awaitHead(probe: Boolean = false): Block {
        val started = System.nanoTime()
        var retry = false
        while (true) {
            val head = synchronized(this) {
                checkActive()
                pending.first
            }
            val ready = try {
                if (probe) head.result.get(1500, TimeUnit.MILLISECONDS) else waitForBlock(head, retry)
            } catch (error: TimeoutException) {
                if (probe || retry || !retryHead(head)) {
                    stalled = head.node
                    throw IOException(error)
                }
                retry = true
                continue
            } catch (error: ExecutionException) {
                val cause = error.cause
                if (cause !is OpenFailure && cause !is SocketException && cause !is SocketTimeoutException) {
                    throw IOException(cause)
                }
                // Fast refusals can skip multiple unavailable hosts. Never
                // multiply a full timeout by the number of candidate URLs.
                if (probe || (retry && System.nanoTime() - started >= 750_000_000L) || !retryHead(head)) {
                    stalled = head.node
                    throw IOException(cause)
                }
                retry = true
                continue
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                throw InterruptedIOException()
            } catch (_: CancellationException) {
                throw InterruptedIOException()
            }
            recordBlock(head, ready)
            return ready
        }
    }

    private fun recordBlock(head: Pending, ready: Block) {
        checkActive()
        ready.headers.validateDashIdentity(ready.total, total, tag)
        cooldownWindows.remove(head.node)
        if (ready.size >= MIN_BLOCK) {
            val rate = ready.size.toDouble() / ready.elapsedNanos.coerceAtLeast(50_000_000L)
            val old = rates[head.node]
            rates[head.node] = if (old == null) rate else (old + rate) / 2
        }
    }

    /** Retry a stuck first range on another direct node while preserving order. */
    @Synchronized
    private fun retryHead(head: Pending): Boolean {
        checkActive()
        if (pending.firstOrNull() !== head) return false
        // Prefer a proven peer, then an idle host outside the current window.
        // Two blocked requests must not retry each other while a spare exists.
        val alternate = readyPeer(head) ?: nodes.asSequence()
            .filter { it != head.node && next >= (cooldownUntil[it] ?: 0L) }
            .minByOrNull { node -> pending.count { it.node == node } }
            ?: return false
        val spec = request.subrange(head.position, head.size).withUri(alternate)
        val progress = Progress()
        val replacement = try {
            workers.submit<Block> { fetch(spec, null, progress) }
        } catch (_: RejectedExecutionException) {
            return false
        }
        pending.removeFirst()
        head.result.cancel(true)
        // Increase the distance between probes of a persistently dead host.
        // A valid block restores its normal one-window retry interval.
        val windows = minOf(16, (cooldownWindows[head.node] ?: 0) * 2).coerceAtLeast(1)
        cooldownWindows[head.node] = windows
        cooldownUntil[head.node] = next + width * steadySize * windows
        rates.remove(head.node)
        pending.addFirst(Pending(alternate, head.position, head.size, replacement, progress))
        factory.onStats("DASH 并行 · 队首重试 ${nodes.indexOf(head.node) + 1} → ${nodes.indexOf(alternate) + 1}")
        return true
    }

    @Synchronized
    private fun report(size: Int) {
        checkActive()
        sampleBytes += size
        val now = System.nanoTime()
        val elapsed = now - sampleStart
        if (!reported || elapsed >= 500_000_000L) {
            val rate = sampleBytes * 1000.0 / elapsed.coerceAtLeast(1L)
            val hosts = pending.distinctBy { it.node }.size
            factory.onStats(String.format(Locale.US, "%d · %.1f MB/s", hosts, rate))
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
            synchronized(this) { pending.removeFirst() }
            fillWindow(current.data)
            current = awaitHead()
            block = current
            consumed = 0
        }
        if (consumed == 0) report(current.size)
        val count = minOf(length, current.size - consumed)
        synchronized(this) {
            checkActive()
            current.data.copyInto(buffer, offset, consumed, consumed + count)
            consumed += count
            val index = nodes.indexOf(pending.first.node)
            val firstContribution = delivered[index] == 0L
            delivered[index] += count
            if (firstContribution) factory.onDelivery(delivered.toList())
        }
        return count
    }

    @Synchronized
    fun close() {
        if (cancelled) return
        cancelled = true
        for (item in pending) item.result.cancel(true)
        if (reported) {
            factory.onDelivery(delivered.toList())
            factory.onStats("0 · 0.0 MB/s")
        }
    }
}
