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
private const val THIRD = "https://c.example/video"
private const val PEER = "https://x.mcdn.bilivideo.cn:1234/v1/resource/x"
private const val RELAY = "https://x.example/video?os=mcdn"
private const val BLOCK = 65536L
private const val START = 123L
private const val TOTAL = START + BLOCK * 9 + 73

private fun byteAt(position: Long) = (position % 251).toByte()

internal class Server(
    val fault: String = "",
    val resourceSize: Long = TOTAL,
    val bitrate: Long = 1048576L,
) : DataSource.Factory {
    val calls = CopyOnWriteArrayList<DataSpec>()
    val active = AtomicInteger()
    val started = CountDownLatch(2)
    val stopped = CountDownLatch(2)
    val secondDone = CountDownLatch(1)
    val windowStarted = CountDownLatch(minOf(5, TvDashChunks.capacity))
    var delivered = emptyList<Long>()
    val stats = CopyOnWriteArrayList<String>()
    var bufferMs = 100L

    fun source(urls: List<String> = listOf(PEER, A, RELAY, A, B)) =
        TvDashDataSource.Factory(
            this, urls.first(), urls.drop(1), parallel = true, bandwidth = bitrate,
            bufferedMs = { bufferMs }, onStats = { stats.add(it) },
            onDelivery = { delivered = it },
        ).createDataSource()

    override fun createDataSource() = object : DataSource {
        private lateinit var spec: DataSpec
        private var opened = false
        private var cursor = 0L
        private var end = 0L
        private val second get() = spec.uri.toString() == B && spec.position == START + BLOCK

        override fun open(dataSpec: DataSpec): Long {
            check(!opened)
            opened = true
            spec = dataSpec
            active.incrementAndGet()
            calls.add(spec)
            if (fault == "fill window" && spec.length == BLOCK) {
                windowStarted.countDown()
                check(windowStarted.await(3, TimeUnit.SECONDS)) { "Underfilled parallel window" }
            }
            if (fault == "two unavailable") {
                if (uri.toString() in listOf(A, B)) throw IOException("HTTP 503")
                Thread.sleep(50)
            }
            if (fault == "one unavailable" && uri.toString() == THIRD) throw IOException("HTTP 503")
            if (fault.startsWith("recover")) {
                if (spec.length > BLOCK) bufferMs = 20_000L
                if (spec.length == BLOCK && spec.position == START + BLOCK) throw IOException("offline")
                if (fault == "recover transient" && spec.length == BLOCK &&
                    spec.position in START + 16 * BLOCK until START + 21 * BLOCK
                ) throw IOException("temporary outage")
            }
            started.countDown()
            cursor = spec.position
            end = if (spec.length < 0) resourceSize else minOf(resourceSize, cursor + spec.length)
            if (fault == "direct offline" && uri.toString() in listOf(A, B)) throw IOException()
            if (cursor >= resourceSize) throw IOException("416")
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
            val total = resourceSize + if (second && fault == "total") 1 else 0
            return mapOf(
                "content-range" to listOf("bytes $start-$last/$total"),
                "ETag" to listOf(if ((second && fault == "tag") ||
                    (fault == "recover changed" && spec.length == BLOCK && spec.position > START)
                ) "\"other\"" else "\"video\""),
                "Content-Encoding" to listOf(if (second && fault == "gzip") "gzip" else "identity"),
            )
        }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            if (fault == "uneven" && uri.toString() == A) Thread.sleep(2)
            if (fault == "progress" && spec.length == BLOCK && spec.position < START + 2 * BLOCK) {
                Thread.sleep(90)
            }
            if (fault == "reset" && second) throw java.net.SocketException("reset")
            if (fault == "short tail" && spec.position == START + BLOCK * 8 && cursor == spec.position) {
                Thread.sleep(950)
            }
            if (fault == "first two" && spec.position < START + 2 * BLOCK && uri.toString() != THIRD ||
                fault == "block" || (fault == "slow" && uri.toString() == A && spec.position == START) ||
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
            if (opened) {
                opened = false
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
        check(server.active.get() == 0) { "Active after stop: ${server.active.get()}" }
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
    check(sameHost.calls.all { it.uri.toString() == A && it.length in 1..BLOCK })
    check(sameHost.calls.size == 10)
    val single = Server()
    consume(single.source(listOf(A)), -1)
    check(single.calls.size == 10 && single.stats.first().startsWith("1 · "))
    val hosts = listOf(A, B, THIRD, "https://d.example/video", "https://e.example/video")
    val window = Server("fill window")
    consume(window.source(hosts + listOf(PEER, RELAY, "$A&second")), -1)
    check(window.calls.map { it.uri.toString() }.toSet() == hosts.toSet())
    check(window.calls.all { it.length in 1..BLOCK } && window.active.get() == 0)
    check(window.delivered.size == hosts.size && window.delivered.all { it > 0L })
    check(window.delivered.sum() == TOTAL - START)
    val shared = Server(resourceSize = START + 32 * BLOCK, bitrate = 4_194_304L)
    consume(shared.source(hosts), 32 * BLOCK)
    val firstWindow = shared.calls.sortedBy { it.position }.take(minOf(hosts.size, TvDashChunks.capacity))
    check(firstWindow.sumOf { it.length } <= shared.bitrate / 8) {
        "Parallel startup requested more than one second of video on a shared link"
    }
    check(shared.delivered.all { it > 0L } && shared.delivered.sum() == 32 * BLOCK)
    val partial = Server("one unavailable")
    consume(partial.source(hosts), -1)
    check(partial.calls.all { it.length in 1..BLOCK }) { "One failure disabled healthy peers" }
    check(partial.calls.count { it.position == START + 2 * BLOCK } == 2)
    val persistent = Server("one unavailable", START + 128 * BLOCK)
    consume(persistent.source(listOf(A, THIRD)), 128 * BLOCK)
    val failures = persistent.calls.count { it.uri.toString() == THIRD }
    check(failures in 2..9) { "Persistently unavailable host retried $failures times" }
    check(persistent.delivered == listOf(128 * BLOCK, 0L))
    val unavailable = Server("two unavailable")
    consume(unavailable.source(hosts), -1)
    check(unavailable.delivered.sum() == TOTAL - START) { "Failed to reach a healthy third server" }
    check(unavailable.delivered.take(2) == listOf(0L, 0L))
    check(unavailable.calls.all { it.length in 1..BLOCK } && unavailable.active.get() == 0)
    for (fault in listOf("recover", "recover changed", "recover transient")) {
        val size = 64 * BLOCK
        val server = Server(fault, START + size)
        consume(server.source(listOf(A, B)), size)
        val fallback = server.calls.single { it.length > BLOCK }
        check(fallback.position == START + BLOCK)
        val later = server.calls.dropWhile { it !== fallback }.drop(1)
        check(later.isNotEmpty()) { "Parallel mode never recovered after the buffer refilled" }
        val recovered = server.stats.any { it.contains("恢复并行") }
        check(recovered == (fault != "recover changed")) { "Incorrect recovery for $fault" }
        if (fault == "recover transient") {
            check(later.any { it.position in START + 16 * BLOCK until START + 21 * BLOCK })
            check(later.any { it.position >= START + 49 * BLOCK })
        }
        if (recovered) check(later.map { it.uri.toString() }.toSet() == setOf(A, B))
        check(server.active.get() == 0) { "$fault active: ${server.active.get()}" }
    }
    val uneven = Server("uneven", START + 32 * BLOCK, 4_194_304L)
    consume(uneven.source(listOf(A, B)), 32 * BLOCK)
    val slowBytes = uneven.calls.filter { it.uri.toString() == A }.sumOf { it.length }
    check(slowBytes in BLOCK until 16 * BLOCK) { "Slow node received $slowBytes of ${32 * BLOCK}" }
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
    check(slow.stats.none { it.contains("sig=") })
    check(slow.calls.any { it.uri.toString() == A && it.position > START })
    check(slow.calls.indexOfFirst { it.position == START + 2 * BLOCK } <
        slow.calls.indexOfFirst { it.uri.toString() == B && it.position == START })
    check(slow.stopped.await(1, TimeUnit.SECONDS))
    val reset = Server("reset")
    consume(reset.source(), -1)
    check(reset.calls.all { it.length in 1..BLOCK })
    check(reset.calls.any { it.position == START + BLOCK && it.uri.toString() == A })
    val shortTail = Server("short tail")
    consume(shortTail.source(), -1)
    check(shortTail.calls.size == 10) { "A tiny final range triggered a spurious retry" }
    val congested = Server("first two")
    consume(congested.source(listOf(A, B, THIRD)), -1)
    for (position in listOf(START, START + BLOCK)) {
        val attempts = congested.calls.filter { it.position == position }
        check(attempts.size == 2 && attempts.last().uri.toString() == THIRD)
    }
    check(congested.calls.all { it.length in 1..BLOCK })
    val allSlow = Server("progress")
    consume(allSlow.source(), -1)
    check(allSlow.calls.size == 10 && allSlow.calls.all { it.length in 1..BLOCK }) {
        "Cancelled progressing ranges without a faster peer: ${allSlow.calls.size} requests"
    }
    check(allSlow.active.get() == 0)
    val size = 12L * 1024 * 1024 + 17
    val highRate = Server(resourceSize = START + size, bitrate = 80_000_000L)
    consume(highRate.source(listOf(A, B)), size)
    val ranges = highRate.calls.sortedBy { it.position }
    check(ranges.first().length <= 256 * 1024)
    check(ranges.size <= 16 && ranges.all { it.length in 1..1024 * 1024L }) {
        "High bitrate stream used ${ranges.size} ranges"
    }
    check(highRate.active.get() == 0)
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
