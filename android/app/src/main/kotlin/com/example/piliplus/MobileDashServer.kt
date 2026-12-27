package com.example.piliplus

import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import java.io.Closeable
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.SynchronousQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** One mpv session. Paths select registered tracks, never arbitrary remote URLs. */
@UnstableApi
internal class MobileDashServer(tracks: Map<String, Track>) : Closeable {
    class Track(val uri: String, val factory: DataSource.Factory) {
        @Volatile var total: Long? = null
            private set
        private var tag: String? = null

        // A seek opens a new DataSource. Pin the identity across mpv requests
        // as well as across mirrors within a single request.
        @Synchronized
        fun validate(source: DataSource, position: Long, size: Long) {
            val headers = source.responseHeaders
            val range = headers.dashRange(position)
            val actual = if (range == null) {
                headers.header("Content-Length")?.toLongOrNull() ?: size
            } else range.total ?: size
            if (size <= 0 || actual != size) throw IOException("Unexpected DASH size")
            headers.validateDashIdentity(actual, total, tag)
            if (tag == null) tag = headers.header("ETag")
            total = size
        }
    }

    private val routes = tracks.mapKeys { "/" + UUID.randomUUID() + "/" + it.key }
    private val clients = ConcurrentHashMap.newKeySet<Socket>()
    // Video and audio can each have an old and a new request during a seek.
    private val workers = ThreadPoolExecutor(
        0, 4, 10, TimeUnit.SECONDS, SynchronousQueue(),
        { task -> Thread(task, "MobileDashStream").apply { isDaemon = true } },
    )
    private val server = ServerSocket(0, 4, InetAddress.getByName("127.0.0.1"))
    val urls = routes.keys.associate { path ->
        path.substringAfterLast('/') to "http://127.0.0.1:" + server.localPort + path
    }

    init {
        thread(name = "MobileDashListener", isDaemon = true) {
            try {
                while (!server.isClosed) {
                    val client = server.accept()
                    clients.add(client)
                    try {
                        workers.execute {
                            try {
                                client.use { serve(it) }
                            } catch (_: IOException) {
                                // mpv closes the old socket on seek.
                            } finally {
                                clients.remove(client)
                            }
                        }
                    } catch (_: RejectedExecutionException) {
                        clients.remove(client)
                        client.close()
                    }
                }
            } catch (_: IOException) {
                // Closing the listener interrupts accept().
            } finally {
                close()
            }
        }
    }

    override fun close() {
        runCatching { server.close() }
        workers.shutdownNow()
        clients.forEach { runCatching { it.close() } }
    }

    private fun InputStream.headers(): List<String>? {
        val bytes = ByteArray(8192)
        for (i in bytes.indices) {
            val value = read()
            if (value < 0) return null
            bytes[i] = value.toByte()
            if (i >= 3 && value == 10 && bytes[i - 1].toInt() == 13 &&
                bytes[i - 2].toInt() == 10 && bytes[i - 3].toInt() == 13
            ) return String(bytes, 0, i - 3, Charsets.US_ASCII).split("\r\n")
        }
        return null
    }

    private fun OutputStream.respond(status: String, length: Long = 0, range: String? = null) {
        val headers = buildString {
            append("HTTP/1.1 $status\r\nConnection: close\r\nAccept-Ranges: bytes\r\n")
            append("Content-Length: $length\r\nCache-Control: no-store\r\n")
            if (range != null) append("Content-Range: bytes $range\r\n")
            append("\r\n")
        }
        write(headers.toByteArray(Charsets.US_ASCII))
    }

    private fun parseRange(value: String?, size: Long): LongRange? {
        if (value == null) return 0L until size
        val (_, first, end) = RANGE.matchEntire(value)?.groupValues ?: return null
        if (first.isEmpty()) {
            val suffix = end.toLongOrNull()?.takeIf { it > 0 } ?: return null
            return (size - suffix).coerceAtLeast(0) until size
        }
        val start = first.toLongOrNull() ?: return null
        val last = if (end.isEmpty()) size - 1 else end.toLongOrNull() ?: return null
        if (start >= size || start > last) return null
        return start..minOf(last, size - 1)
    }

    private fun serve(client: Socket) {
        client.soTimeout = 5000
        val out = client.getOutputStream()
        val lines = client.getInputStream().buffered().headers() ?: return
        val request = lines.first().split(' ')
        val path = request.getOrNull(1) ?: return out.respond("400 Bad Request")
        val track = routes[path] ?: return out.respond("404 Not Found")
        val head = request.first() == "HEAD"
        if (!head && request.first() != "GET") return out.respond("405 Method Not Allowed")
        val ranges = lines.drop(1).filter { it.startsWith("Range:", ignoreCase = true) }
        val range = ranges.firstOrNull()?.substringAfter(':')?.trim()
        if (ranges.size > 1 || range != null && !RANGE.matches(range)) {
            return out.respond("400 Bad Request")
        }

        var sent = false
        val source = track.factory.createDataSource()
        try {
            val spec = DataSpec.Builder().setUri(track.uri)
            // Reuse the first open for mpv's usual open-ended GET at offset zero.
            // A suffix or arbitrary initial seek needs a size probe first.
            val knownSize = track.total
            val fromZero = range == null || range == "bytes=0-"
            val total = knownSize ?: source.open(spec.build()).also {
                track.validate(source, 0, it)
            }
            val bytes = parseRange(range, total)
                ?: return out.respond("416 Range Not Satisfiable", range = "*/$total")
            val length = bytes.last - bytes.first + 1
            if (!head && (knownSize != null || !fromZero)) {
                if (knownSize == null) source.close()
                spec.setPosition(bytes.first)
                if (bytes.last < total - 1) spec.setLength(length)
                if (source.open(spec.build()) != length) throw IOException("Unexpected DASH size")
                track.validate(source, bytes.first, total)
            }
            sent = true
            if (range == null) out.respond("200 OK", length)
            else out.respond("206 Partial Content", length, bytes.first.toString() + "-" + bytes.last + "/$total")
            if (head) return
            val buffer = ByteArray(64 * 1024)
            var remaining = length
            while (remaining > 0 && !client.isClosed) {
                val count = source.read(buffer, 0, minOf(remaining, buffer.size.toLong()).toInt())
                if (count <= 0) break
                out.write(buffer, 0, count)
                remaining -= count
            }
        } catch (_: IOException) {
            if (!sent) out.respond("502 Bad Gateway")
        } finally {
            source.close()
        }
    }

    private companion object {
        val RANGE = Regex("""bytes=(\d*)-(\d*)""", RegexOption.IGNORE_CASE)
    }
}
