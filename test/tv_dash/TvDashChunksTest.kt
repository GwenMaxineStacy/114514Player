package com.example.piliplus

import androidx.media3.common.C
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

private const val A = "https://a.example/video?sig=1%2b2"
private const val B = "https://b.example/video"
private const val PEER = "https://x.mcdn.bilivideo.cn:1234/v1/resource/x"
private const val RELAY = "https://x.example/video?os=mcdn"
private const val BLOCK = 65536L
private const val START = 123L
private const val TOTAL = START + BLOCK * 9 + 73

private fun byteAt(position: Long) = (position % 251).toByte()

private class Server(val fault: String = "") : DataSource.Factory {
    val calls = CopyOnWriteArrayList<DataSpec>()
    val active = AtomicInteger()
    val started = CountDownLatch(2)
    val stopped = CountDownLatch(2)
    val secondDone = CountDownLatch(1)
    val stats = CopyOnWriteArrayList<String>()

    fun source(urls: List<String> = listOf(PEER, A, RELAY, A, B)) =
        TvDashDataSource.Factory(
            this, urls.first(), urls.drop(1), parallel = true, bandwidth = 1048576L,
            bufferedMs = { 100L }, onStats = { stats.add(it) },
        ).createDataSource()

    override fun createDataSource() = object : DataSource {
        private lateinit var spec: DataSpec
        private var cursor = 0L
        private var end = 0L
        private val second get() = spec.uri.toString() == B && spec.position == START + BLOCK

        override fun open(dataSpec: DataSpec): Long {
            spec = dataSpec
            active.incrementAndGet()
            calls.add(spec)
            started.countDown()
            cursor = spec.position
            end = if (spec.length < 0) TOTAL else minOf(TOTAL, cursor + spec.length)
            if (fault == "direct offline" && uri.toString() in listOf(A, B)) throw IOException()
            if (cursor >= TOTAL) throw IOException("416")
            return if (spec.length < 0) end - cursor else spec.length
        }

        override fun getUri() = spec.uri
        override fun getResponseHeaders(): Map<String, List<String>> {
            if (fault == "no range") return emptyMap()
            if (fault.startsWith("full") && spec.length > BLOCK) {
                val tag = if (fault == "full changed") "\"other\"" else "\"video\""
                val size = if (fault == "full truncated") TOTAL - 1 else TOTAL
                return mapOf("ETag" to listOf(tag), "Content-Length" to listOf("$size"))
            }
            val start = spec.position + if (second && fault == "start") 1 else 0
            val last = end - if (second && fault == "end") 2 else 1
            val total = TOTAL + if (second && fault == "total") 1 else 0
            return mapOf(
                "content-range" to listOf("bytes $start-$last/$total"),
                "ETag" to listOf(if (second && fault == "tag") "\"other\"" else "\"video\""),
                "Content-Encoding" to listOf(if (second && fault == "gzip") "gzip" else "identity"),
            )
        }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            if (fault == "block" || (fault == "slow" && uri.toString() == A) ||
                (fault == "second blocked" && second)
            ) {
                try {
                    Thread.sleep(10000)
                } catch (_: InterruptedException) {
                    throw InterruptedIOException()
                }
                error("stalled request was never cancelled")
            }
            if (fault == "reverse" && cursor == START) check(secondDone.await(1, TimeUnit.SECONDS))
            if (uri.toString() == B && spec.length == BLOCK && fault.startsWith("full")) {
                throw IOException("backup failed")
            }
            if (cursor == end || (second && fault == "short" && cursor > spec.position)) {
                return C.RESULT_END_OF_INPUT
            }
            val count = minOf(length.toLong(), 3011L, end - cursor).toInt()
            repeat(count) {
                buffer[offset + it] = if (second && fault in listOf("tag", "total")) 0 else byteAt(cursor)
                cursor++
            }
            if (second && cursor == end) secondDone.countDown()
            return count
        }

        override fun close() {
            if (::spec.isInitialized) {
                active.decrementAndGet()
                stopped.countDown()
            }
        }
        override fun addTransferListener(transferListener: TransferListener) = Unit
    }
}

private fun request(size: Long) = DataSpec.Builder().setUri(A).setPosition(START)
    .setUriPositionOffset(500).setLength(size).setHttpRequestHeaders(mapOf("X-Test" to "ok")).build()

private fun consume(source: DataSource, size: Long) {
    val expected = if (size < 0) TOTAL - START else size
    check(source.open(request(size)) == expected)
    val bytes = ByteArray(8192)
    var cursor = START
    check(source.read(bytes, 0, 0) == 0)
    while (true) {
        val count = source.read(bytes, 3, bytes.size - 3)
        if (count == C.RESULT_END_OF_INPUT) break
        check(count > 0)
        repeat(count) { check(bytes[it + 3] == byteAt(cursor++)) }
    }
    check(cursor == START + expected)
    source.close()
}

private fun cancellation(interrupt: Boolean) {
    val server = Server("block")
    val source = server.source()
    var failure: Throwable? = null
    val reader = thread {
        failure = runCatching { source.open(request(-1)) }.exceptionOrNull()
    }
    check(server.started.await(2, TimeUnit.SECONDS))
    if (interrupt) reader.interrupt() else source.close()
    reader.join(1000)
    check(!reader.isAlive && failure is InterruptedIOException)
    check(server.stopped.await(1, TimeUnit.SECONDS))
    check(server.calls.size == 2 && server.active.get() == 0)
    source.close()
}

internal fun checkParallelDash() {
    checkProgressiveRequests()
    for (size in listOf(-1L, 5 * BLOCK + 3)) {
        val server = Server("reverse")
        val source = server.source()
        consume(source, size)
        val calls = server.calls.sortedBy { it.position }
        check(calls.size == if (size < 0) 10 else 6)
        calls.forEachIndexed { i, spec ->
            check(spec.position == START + i * BLOCK && spec.length in 1..BLOCK)
            check(spec.uri.toString() == if (i % 2 == 0) A else B)
            check(spec.uriPositionOffset == 500L && spec.httpRequestHeaders["X-Test"] == "ok")
        }
        check(server.stats.first().matches(Regex("""2 · \d+\.\d MB/s""")))
        check(server.stats.last() == "0 · 0.0 MB/s")
        check(server.active.get() == 0)
        consume(source, 23)
        check(server.calls.last().length == 23L)
    }
    for (fault in listOf("start", "end", "total", "short", "tag", "gzip")) {
        val server = Server(fault)
        consume(server.source(), -1)
        check(server.calls.any { it.position == START + BLOCK && it.length == TOTAL - START - BLOCK && it.uri.toString() == A })
    }
    val noRange = Server("no range")
    consume(noRange.source(), -1)
    check(noRange.calls.any { it.length == -1L })
    val offline = Server("direct offline")
    consume(offline.source(), -1)
    check(offline.calls.filter { it.length < 0 }.map { it.uri.toString() } == listOf(A, B, PEER))
    val peers = Server()
    consume(peers.source(listOf(PEER, RELAY)), -1)
    check(peers.calls.single().uri.toString() == PEER)
    val sameHost = Server()
    consume(sameHost.source(listOf(A, "$A&other=1", PEER)), -1)
    check(sameHost.calls.single().uri.toString() == A)
    val window = Server()
    val triple = window.source(listOf(A, B, "https://c.example/video", "https://d.example/video"))
    check(triple.open(request(-1)) == TOTAL - START)
    check(window.stopped.await(1, TimeUnit.SECONDS))
    check(window.calls.size <= 3)
    triple.close()
    val tail = Server()
    val end = tail.source()
    check(end.open(request(-1).buildUpon().setPosition(TOTAL - 7).build()) == 7L)
    val bytes = ByteArray(10)
    check(end.read(bytes, 1, 9) == 7)
    repeat(7) { check(bytes[it + 1] == byteAt(TOTAL - 7 + it)) }
    check(end.read(bytes, 1, 9) == -1)
    end.close()
    cancellation(false)
    cancellation(true)
    val blocked = Server("second blocked")
    val reading = blocked.source()
    check(reading.open(request(2 * BLOCK)) == 2 * BLOCK)
    check(blocked.started.await(1, TimeUnit.SECONDS))
    val first = ByteArray(BLOCK.toInt())
    check(reading.read(first, 0, first.size) == first.size)
    var failure: Throwable? = null
    val reader = thread {
        failure = runCatching { reading.read(first, 0, first.size) }.exceptionOrNull()
    }
    reading.close()
    reader.join(1000)
    check(!reader.isAlive && failure is InterruptedIOException)
    check(blocked.stopped.await(1, TimeUnit.SECONDS) && blocked.calls.size == 2)
    val slow = Server("slow")
    consume(slow.source(), -1)
    check(slow.calls.any {
        it.uri.toString() == B && it.position == START && it.length == BLOCK
    })
    check(slow.stats.any { it.contains("队首重试") })
    check(slow.stopped.await(1, TimeUnit.SECONDS))
    println("parallel DASH ordering, validation, resume, peer priority, cancellation and slow node passed")
}

private fun checkProgressiveRequests() {
    for (fault in listOf("full", "full changed", "full truncated")) {
        for (position in listOf(0L, START)) {
            val server = Server(fault)
            val source = server.source(listOf(A, B))
            // Match ProgressiveMediaPeriod.ExtractingLoadable, including its seek validator.
            val headers = mutableMapOf("Icy-MetaData" to "1")
            if (position > 0) headers["If-Range"] = "\"video\""
            val spec = DataSpec.Builder().setUri(A).setPosition(position)
                .setFlags(DataSpec.FLAG_DONT_CACHE_IF_LENGTH_UNKNOWN or DataSpec.FLAG_ALLOW_CACHE_FRAGMENTATION)
                .setHttpRequestHeaders(headers).build()
            try {
                check(source.open(spec) == TOTAL - position)
                val bytes = ByteArray(BLOCK.toInt())
                check(source.read(bytes, 0, bytes.size) == bytes.size)
                check(server.stats.first().startsWith("2 · "))
                val resume = runCatching { source.read(bytes, 0, bytes.size) }
                if (fault == "full") {
                    val count = resume.getOrThrow()
                    check(count > 0)
                    repeat(count) { check(bytes[it] == byteAt(position + BLOCK + it)) }
                } else {
                    check(resume.exceptionOrNull() is IOException)
                }
                check(server.calls.any { it.position == position + BLOCK && it.length > BLOCK })
                check(server.calls.all { it.flags == 6 && it.httpRequestHeaders == headers })
            } finally {
                source.close()
            }
        }
    }
}
